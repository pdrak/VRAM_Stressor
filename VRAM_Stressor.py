AUTHOR = "Petros Drakoulis, petros.drakoulis@gmail.com"
VERSION = "1.0"
print("*** VRAM Stressor " + VERSION + " by " + AUTHOR + " ***\n")

import argparse
import ctypes
import struct
import sys
import time
import warnings
warnings.filterwarnings("ignore", message="Failed to initialize NumPy")
import torch

# --- Settings / Constants ---
RESERVE_MB = 200              # VRAM left free to avoid Sysmem Fallback
ITERS_PER_UPDATE = 20         # Number of iterations per console update (and averaging window)
DEFAULT_BLOCKING_SYNC = True  # Default for CUDA Blocking Sync (low CPU usage/temperature)
DEFAULT_MINUTES = -1.0        # -1 = infinite loop

def hex_to_float(h: str) -> float:
    return struct.unpack("!f", bytes.fromhex(h))[0]

def format_time(seconds: float) -> str:
    total_sec = max(0, int(seconds))
    hrs, rem = divmod(total_sec, 3600)
    mins, secs = divmod(rem, 60)
    if hrs > 0:
        return f"{hrs:02d}:{mins:02d}:{secs:02d}"
    return f"{mins:02d}:{secs:02d}"

def enable_blocking_sync(device_index: int = 0) -> bool:
    """Sets CU_CTX_SCHED_BLOCKING_SYNC (0x04) on the primary context before PyTorch initializes it."""
    lib_name = "nvcuda.dll" if sys.platform == "win32" else "libcuda.so.1"
    try:
        cuda = ctypes.CDLL(lib_name)
        if cuda.cuInit(0) != 0:
            return False
        res = cuda.cuDevicePrimaryCtxSetFlags(ctypes.c_int(device_index), ctypes.c_uint(0x04))
        return res == 0
    except OSError:
        return False

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="PyTorch VRAM Bandwidth & Stability Stress Test")
    parser.add_argument(
        "--blocking-sync",
        action=argparse.BooleanOptionalAction,
        default=DEFAULT_BLOCKING_SYNC,
        help=f"Enable/disable CUDA Blocking Sync (default: {DEFAULT_BLOCKING_SYNC})",
    )
    parser.add_argument(
        "-m", "--minutes",
        type=float,
        default=DEFAULT_MINUTES,
        help="Test duration in minutes. Use -1 for infinite loop (default: -1).",
    )
    return parser.parse_args()

def main():
    args = parse_args()

    # Must be called before any CUDA context initialization
    blocking_active = False
    if args.blocking_sync:
        blocking_active = enable_blocking_sync(0)

    if not torch.cuda.is_available():
        print("No CUDA GPU found.")
        sys.exit(1)

    if args.minutes != -1 and args.minutes <= 0:
        print("Duration (--minutes) must be > 0 or -1 for infinite loop.")
        sys.exit(1)

    duration_sec = None if args.minutes == -1 else args.minutes * 60.0

    device = torch.device("cuda:0")
    props = torch.cuda.get_device_properties(device)
    free_bytes, total_bytes = torch.cuda.mem_get_info(device)

    reserve_bytes = RESERVE_MB * 1024 * 1024
    usable_bytes = free_bytes - reserve_bytes
    if usable_bytes <= 0:
        print(f"Too little free VRAM ({free_bytes / 1e6:.0f} MB).")
        sys.exit(1)

    num_pairs = usable_bytes // 16
    tensor_bytes = num_pairs * 8
    allocated_gb = (2 * tensor_bytes) / (1024 ** 3)

    sync_status = "ON" if blocking_active else ("OFF (failed to enable)" if args.blocking_sync else "OFF")
    dur_label = "Infinite (Ctrl+C to stop)" if duration_sec is None else f"{args.minutes:g} minutes"

    print(f"GPU: {props.name} | Total VRAM: {total_bytes / (1024**3):.2f} GB")
    print(f"Allocated: {allocated_gb:.2f} GB VRAM (2 x {tensor_bytes / (1024**3):.2f} GB) | Reserve: {RESERVE_MB} MB")
    print(f"Blocking Sync: {sync_status} | Update every: {ITERS_PER_UPDATE} iters | Duration: {dur_label}\n")

    val_a = hex_to_float("3FAAAAAA")
    val_b = hex_to_float("BF555555")
    pattern = torch.tensor([[val_a, val_b]], dtype=torch.float32, device=device)

    A = torch.empty((num_pairs, 2), dtype=torch.float32, device=device)
    B = torch.empty((num_pairs, 2), dtype=torch.float32, device=device)
    A.copy_(pattern)

    # Warmup to ramp clocks up to P0 state
    for _ in range(3):
        torch.mul(A, 2.0, out=B)
        torch.mul(B, 0.5, out=A)
    torch.cuda.synchronize()

    start_ev = torch.cuda.Event(enable_timing=True)
    end_ev = torch.cuda.Event(enable_timing=True, blocking=args.blocking_sync)

    bytes_per_update = 4 * tensor_bytes * ITERS_PER_UPDATE
    max_bw = 0.0
    min_bw = float("inf")
    bw_sum = 0.0
    trimmed_avg = None
    pass_num = 0
    test_start = time.perf_counter()

    try:
        while True:
            pass_num += 1
            start_ev.record()
            for _ in range(ITERS_PER_UPDATE):
                torch.mul(A, 2.0, out=B)
                torch.mul(B, 0.5, out=A)
            end_ev.record()
            end_ev.synchronize()

            elapsed_ms = start_ev.elapsed_time(end_ev)
            bw_gbs = bytes_per_update / (elapsed_ms * 1e6)

            bw_sum += bw_gbs
            if bw_gbs > max_bw:
                max_bw = bw_gbs
            if bw_gbs < min_bw:
                min_bw = bw_gbs

            if pass_num >= 3:
                trimmed_avg = (bw_sum - max_bw - min_bw) / (pass_num - 2)
                avg_str = f"{trimmed_avg:6.1f} GB/s"
            else:
                avg_str = "   ---     "

            drop_pct = ((max_bw - bw_gbs) / max_bw) * 100.0 if max_bw > 0 else 0.0
            elapsed_total = time.perf_counter() - test_start

            # Strict error check reusing B (0 extra VRAM)
            torch.sub(A, pattern, out=B)
            B.abs_()
            err_sum = B.sum()

            err_val = err_sum.item()
            if torch.isnan(err_sum).item() or torch.isinf(err_sum).item() or err_val != 0.0:
                nan_count = torch.isnan(A).sum().item()
                inf_count = torch.isinf(A).sum().item()
                bad_count = (A != pattern).sum().item()
                print(
                    f"\n\n[CRASH / VRAM ERROR at pass #{pass_num} ({format_time(elapsed_total)})]"
                    f"\n  -> Err Sum: {err_val}"
                    f"\n  -> NaNs: {nan_count} | Infs: {inf_count} | Total corrupted floats: {bad_count}"
                    f"\n  -> Last: {bw_gbs:.1f} GB/s | Avg: {avg_str.strip()} | Max: {max_bw:.1f} GB/s"
                )
                sys.exit(2)

            if duration_sec is not None:
                time_str = f"{format_time(elapsed_total)}/{format_time(duration_sec)}"
            else:
                time_str = format_time(elapsed_total)

            sys.stdout.write(
                f"\r#{pass_num:05d} [{time_str}] | "
                f"Now: {bw_gbs:6.1f} GB/s | "
                f"Avg: {avg_str} | "
                f"Max: {max_bw:6.1f} GB/s | "
                #f"Drop from Max: {drop_pct:5.1f}% | "
                f"OK"
            )
            sys.stdout.flush()

            if duration_sec is not None and elapsed_total >= duration_sec:
                break

    except KeyboardInterrupt:
        pass

    elapsed_total = time.perf_counter() - test_start
    avg_out = f"{trimmed_avg:.1f} GB/s" if trimmed_avg is not None else "N/A"
    min_out = f"{min_bw:.1f} GB/s" if min_bw != float("inf") else "N/A"
    print(
        f"\n\nCompleted ({pass_num} passes in {format_time(elapsed_total)})."
        f"\n  -> Avg: {avg_out}"
        f"\n  -> Max: {max_bw:.1f} GB/s | Min: {min_out}"
    )

if __name__ == "__main__":
    main()