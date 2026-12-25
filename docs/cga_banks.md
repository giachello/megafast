# Odd/Even Lines In CGA memory model

On the IBM CGA schematic (specifically multiplexer U49 driving DRAM address bit A13), the 8 KB bank selection is controlled by a hardware multiplexer switched by the GRPH signal (0x3D8 bit 1):

- In Text Mode (GRPH = 0): U49 routes MA12 (bit 12 of the 6845's memory address counter) to DRAM A13. This allows text mode to address all 16 KB linearly (0x0000–0x3FFF).
- In Graphics Mode (GRPH = 1): U49 disconnects MA12 and routes RA0 (Row Address bit 0) to DRAM A13 instead.

Because MA12 is physically disconnected from the video RAM bus in graphics mode, setting start_addr to 0x1000 (which sets bit 12 of MA) has zero effect on the memory fetch:

- start_addr = 0x1000 produces the exact same screen output as start_addr = 0x0000.
- start_addr = 0x1FFF produces the exact same screen output as start_addr = 0x0FFF.
- RA0 = 0 always reads from the 0x0000–0x1FFF bank, and RA0 = 1 always reads from the 0x2000–0x3FFF bank.

If you are observing odd and even scanlines swapping when start_addr reaches 0x1000 (byte offset 0x2000), it is due to one of two things:

1. Software or Emulator Bug: Some older or simplified PC emulators (or custom FPGA cores) implement CGA graphics addressing as (start_addr * 2) + (ra0 * 0x2000) using an ADD or XOR instead of masking start_addr to 12 bits (start_addr & 0x0FFF). In those emulators, bit 12 (0x1000) bleeds into A13 and flips the two 8 KB banks.
2. Memory Layout Limitation (No 16 KB Linear Buffer): Because MA12 is ignored, you cannot use 0x1000–0x1FFF to point to a second full-screen page in CGA graphics mode. A single 320×200 screen consumes 8,000 bytes (0x1F40) out of each 8 KB bank (0x0000–0x1F3F and 0x2000–0x3F3F), leaving only 192 bytes (96 words) of unused VRAM per bank (0x1F40–0x1FFF and 0x3F40–0x3FFF).

