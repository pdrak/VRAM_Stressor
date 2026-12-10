![VRAM Stressor](assets/banner1.jpeg)

# VRAM Stressor

### You don't need fancy tools!

The only GPU memory stressor and integrity tester you will ever need.
(Unfortunately, it currently works only for NVIDIA/CUDA, no AMD support. Tested from GTX 10xx to RTX 50xx series.)

It is just a Python/PyTorch script;
You only need to create a virtual environment, install a CUDA-enabled build of PyTorch in it and run the script.
For newbies' ease, I provide you with two .bat scripts 1) `Create_Environment.bat` and 2) `Run_VRAM_Stressor.bat` that create the virtual environment and run the script.
It is not guaranteed that the automated scripts will work for all PCs. On the Linux side, I trust users to create the environment and run it properly on their own :)

It is intentionally super light on the CPU and GPU cores, targeting maximum stress on the memory controller and chips.
It is advisable to run it concurrently with a GPU core stressor like FurMark (and if the GPU shares tight space, or even more so, a heatsink with the CPU, also with a CPU stressor like IBT), so that residual heat, potential voltage micro-fluctuations and electrical interference place their maximum effects on the "poor" chips.
For example, on my RTX 3060 laptop, running the tool alone allows for error-free, multi-hour, 8010 MHz VRAM operation, while adding the effects of intense CPU and GPU cores stressing, drops the error-free frequency to "only" 7970 MHz.

The way I use it is by running the script in the background and using Afterburner to slide up the memory offset, applying newly increasing frequencies of 50 MHz every 10 seconds.
When the tool throws an exception (either a traceable bit-error or a generic CUDA segmentation fault), slide the memory back to the previous 50 MHz step and either leave it there, or play with 10 MHz steps past that for more accuracy.

Note that practically all GTX 10xx series and afterwards (GDDR5+) GPUs run hardware-level memory error detection and replay (EDC/EDR).
This has the implication that increasing the memory frequency does not always translate to increased throughput due to implicit error-correction retries.
So, there is a good possibility that maximum memory performance lies slightly beneath the frequency that results in visible errors.

<p align="center"><strong>THIS, EXACTLY, IS THE POWER OF THIS TOOL</strong></p>

By following the current throughput readings, you can trace the frequency turning point where pushing for more does not increase real performance. Try it!

## Usage

```bash
# Default (infinite loop, CUDA Blocking Sync enabled).
python vram_stretch_test.py

# Run for a fixed duration (e.g., 5 minutes).
python vram_stretch_test.py --minutes 5

# Disable CUDA Blocking Sync (additionally burn one CPU core without the need for a CPU stressor).
python vram_stretch_test.py --no-blocking-sync
```

Normal run output (stopped with `Ctrl+C`):

```text
*** VRAM Stressor 1.0 by Petros Drakoulis, petros.drakoulis@gmail.com ***

GPU: NVIDIA GeForce RTX 3060 Laptop GPU | Total VRAM: 6.00 GB
Allocated: 4.92 GB VRAM (2 x 2.46 GB) | Reserve: 200 MB
Blocking Sync: ON | Update every: 20 iters | Duration: Infinite (Ctrl+C to stop)

#00142 | Now:  312.4 GB/s | Avg:  311.8 GB/s | Max:  314.2 GB/s | OK

Completed (142 passes in 01:42).
  -> Avg: 311.8 GB/s
  -> Max: 314.2 GB/s | Min: 308.5 GB/s
```

When a bit-flip or NaN/Inf is detected output:

```text
[CRASH / VRAM ERROR at pass #00038 (00:27)]
  -> Err Sum: 1.1920928955078125e-07
  -> NaNs: 0 | Infs: 0 | Total corrupted floats: 1
  -> Last: 309.1 GB/s | Avg: 313.4 GB/s | Max: 315.0 GB/s
```

## Deeper info on its workings

Leaving a small portion of GPU memory free to avoid unintended fallback to system RAM (since background OS processes can still consume VRAM even when the system appears idle), the script occupies the remaining available VRAM with two large `float32` tensors.
It fills the memory with high-frequency alternating bit patterns (`0x3FAAAAAA` and `0xBF555555`, featuring complementary `0101…` / `1010…` mantissas across consecutive 32-bit floats) to maximize switching noise and potential crosstalk on the memory bus.
Using these values, it performs lightweight, exact `float32` ping-pong operations (`×2.0` from tensor A to B and `×0.5` from B back to A), which only increment and decrement the IEEE-754 exponent by one, leaving the mantissa untouched with zero rounding error.
This keeps the workload strictly memory-bandwidth-bound: the GPU cores spend minimal time computing, while the entire allocated VRAM is continuously streamed back and forth across the memory bus.
At the end of each batch of iterations (each console update), the full tensor is checked against the original reference pattern (reusing the second tensor as a scratchpad to avoid extra VRAM allocation), catching any `NaN`, `Inf`, or single-bit flip introduced in either tensor during the ping-pong transfers.
In plain words: With default settings (ITERS_PER_UPDATE=19), each console update equals to 19 successful almost-full-length gpu-memory read & write passes.

![VRAM Stressor](assets/banner3.jpeg)

![VRAM Stressor](assets/banner2.jpeg)