In standard CGA graphics modes (both 320×200 and 640×200), the vertical retrace occurs approximately 59.92 times per second (59.92 Hz), or once every 16.69 milliseconds. This rate is identical to CGA text modes. [1] (https://www.vogons.org/viewtopic.php?t=55049), [2] (https://www.minuszerodegrees.net/mda_cga_ega/mda_cga_ega.htm), [3] (http://nerdlypleasures.blogspot.com/2016/05/ibms-cga-hardware-explained.html), [4] (https://book.martypc.net/display-graphics/cga)

Timing Breakdown

• Master Clock & Frame Size: The CGA uses a 14.31818 MHz crystal oscillator and outputs a progressive frame of 262 scanlines, with 912 high-resolution pixel clocks per scanline (238,944 clocks per frame).
• Exact Frequency: Dividing the master clock by the total clocks per frame gives the exact refresh rate: \(\frac{14,318,181.8\text{ Hz}}{238,944} \approx 59.9227\text{ Hz}\) (slightly slower than standard broadcast NTSC's 59.94 Hz because CGA uses 262 non-interlaced scanlines instead of 262.5 interlaced lines).
• Vertical Blanking Duration: Even though graphics modes treat each "character row" as 2 scanlines high (R9 = 1), the MC6845 CRTC's vertical blanking interval (when bit 3 of status port 0x3DA goes high) lasts for 16 scanlines—starting at scanline 226 and ending at scanline 242—which takes about 1.02 milliseconds. [1] (https://www.vogons.org/viewtopic.php?t=47052), [2] (https://www.pcjs.org/blog/2018/05/03/), [3] (https://www.vogons.org/viewtopic.php?t=55049), [4] (https://book.martypc.net/display-graphics/cga)

Timing Metric	CGA Graphics Mode Value
Vertical Refresh Rate	59.92 Hz (once every ~16.69 ms)
Horizontal Scan Rate	15.70 kHz (once every ~63.69 µs)
Total Frame Dimensions	912 clocks × 262 scanlines (200 visible)
Vertical Blank Duration	16 scanlines (~1.02 ms)
PIT Timer Ticks per Frame	~19,912 ticks (at the 1.19318 MHz system timer rate)

If you're writing code to synchronize with the vertical retrace, let me know if you'd like:
Assembly polling loops for port 0x3DAPIT timer synchronization setup for raster effects



Synchronizing the Intel 8253/8254 PIT (Programmable Interval Timer) to the CGA allows you to trigger IRQ0 (INT 08h) at exact scanline positions without wasting CPU cycles polling port 0x3DA.
Because both the CGA and the PIT derive their clocks from the same 14.31818 MHz motherboard crystal, they never drift relative to each other:
• PIT Clock: \(\frac{14.31818\text{ MHz}}{12} \approx 1.19318\text{ MHz}\) (76 PIT ticks per CGA scanline)
• Full CGA Frame: \(262\text{ scanlines} \times 76\text{ ticks} = \mathbf{19,912\text{ PIT ticks}}\)

1. Initial Synchronization (Locking to Vertical Retrace)

To align the PIT with the beam, poll port 0x3DA once at startup to catch the exact start of the vertical retrace, and immediately load the PIT reload value with interrupts disabled.
nasm
cli                     ; Disable interrupts during setup

; Step 1: Wait until we are NOT in vertical retrace (in case we caught it mid-pulse)
mov dx, 0x03DA
.wait_not_vblank:
    in al, dx
    test al, 0x08       ; Bit 3 = Vertical Retrace
    jnz .wait_not_vblank

; Step 2: Wait for the exact rising edge of vertical retrace
.wait_vblank:
    in al, dx
    test al, 0x08
    jz .wait_vblank

; Step 3: Program PIT Channel 0 in Mode 2 (Rate Generator)
mov al, 0x34            ; Channel 0, lobyte/hibyte, Mode 2, binary
out 0x43, al

; Set initial count (e.g., 19912 for once-per-frame, or a scanline offset)
mov ax, 19912           ; Low byte first, then high byte
out 0x40, al
mov al, ah
out 0x40, al

sti                     ; Re-enable interrupts
Use code with caution.

2. Triggering Mid-Screen Raster Splits

If you only need one interrupt per frame at the top of the screen, a constant reload value of 19912 in Mode 2 keeps the timer locked indefinitely. For mid-screen effects (like changing palettes or 0x3D8 mode bits mid-frame), you have two approaches:

Approach A: Reprogramming Reload Values Dynamically (Mode 2)

Because Mode 2 buffers the reload value until the current countdown reaches 1, you can write the delay for the next split while servicing the current interrupt:
1. Sync at VBlank: Set the initial count to reach your first target scanline: Ticks₁ = TargetLine₁ × 76.
2. Inside INT 08h (First Split): Perform your CGA register write (e.g., palette swap on port 0x3D9). Then immediately program the PIT for the distance to the next split: Ticks₂ = (TargetLine₂ - TargetLine₁) × 76.
3. Inside INT 08h (Last Split): Reset the PIT count to cover the remainder of the frame plus the first offset so the cycle repeats seamlessly:
\(\text{Ticks}_{\text{wrap}}=19912-\text{TargetLine}_{\text{last}}+\text{TargetLine}_{1}\)

Approach B: Fixed Scanline Intervals (Simpler, Higher Overhead)

Set the PIT in Mode 2 with a small fixed divisor—such as 76 (every scanline) or 152 (every 2 scanlines)—and increment a line counter inside your INT 08h handler. On a 4.77 MHz 8088, firing an interrupt every 1–2 scanlines consumes significant CPU time, so this is usually reserved for effects needing continuous per-line updates (like wavy horizontal scrolling or full-screen copper bars).

3. Critical Hardware Caveats (8088 & CGA)

• Interrupt Latency Jitter: On a 4.77 MHz 8088, the CPU finishes its current instruction before jumping to INT 08h, and PUSH/POP overhead adds ~70–100 cycles (~15–20 µs, or about 1/3 of a scanline). Always wait for horizontal blanking (bit 0 of 0x3DA = 1) inside your ISR right before writing to CGA registers to prevent snow or mid-line tearing.
• DOS System Clock (18.2 Hz): Overriding INT 08h stops DOS from updating the system time-of-day counter and turning off the floppy drive motor. Accumulate the PIT ticks you've elapsed in a 16-bit variable; whenever it overflows 65536, chain to the original BIOS INT 08h handler instead of sending a manual EOI (mov al, 0x20 / out 0x20, al).
• Drift Check: While crystal-locked on genuine IBM PC/XT hardware, some clones or emulators have slight timing quirks. If running a long demo, re-verifying VBlank alignment once every few seconds prevents cumulative phase drift.
If you're implementing a specific effect, let me know:
• Which CGA registers you plan to change mid-frame (e.g., palette 0x3D9, mode control 0x3D8, or CRTC start address)
• Target CPU (stock 4.77 MHz 8088 vs. faster 286/386)
I can share a complete, jitter-free INT 08h ISR template tailored to that setup.



When programming the Intel 8253/8254 PIT control word (port 0x43), the only difference between 0x34 and 0x36 is the operating mode: 0x34 selects Mode 2 (Rate Generator), while 0x36 selects Mode 3 (Square Wave Generator).

Bit-by-Bit Breakdown


Bit(s)	Field	0x34 (0011 0100b)	0x36 (0011 0110b)
7–6	Channel Select	00 = Channel 0 (0x40)	00 = Channel 0 (0x40)
5–4	Access Mode	11 = Low byte, then high byte	11 = Low byte, then high byte
3–1	Operating Mode	010 = Mode 2 (Rate Generator)	011 = Mode 3 (Square Wave)
0	BCD/Binary	0 = 16-bit binary	0 = 16-bit binary

Bit-by-Bit BreakdownExport to Sheets

Behavioral Differences for Raster Timing

• 0x34 (Mode 2 – Rate Generator):
	• Output waveform: Keeps OUT0 high for N - 1 ticks, then pulses it low for 1 single PIT clock tick when the counter reaches 1.
	• Counting behavior: Decrements by 1 per clock tick.
	• Why use it for raster effects: It natively handles both even and odd reload values with single-tick precision (e.g., if you need an exact odd number of ticks for a specific horizontal offset) and gives a clean, narrow low pulse.
• 0x36 (Mode 3 – Square Wave Generator):
	• Output waveform: Keeps OUT0 high for half the count (\(\lceil N/2 \rceil\)) and low for the other half (\(\lfloor N/2 \rfloor\)), creating a 50% duty cycle square wave. (This is the BIOS default used for the 18.2 Hz system clock.)
	• Counting behavior: Decrements by 2 on every clock tick, reloading twice per full cycle.
	• Why avoid it for dynamic raster splits: Because it decrements by 2 and splits the count into two halves, odd reload values behave asymmetrically (the high half is 1 tick longer than the low half), and reprogramming the counter mid-frame can cause phase confusion depending on whether the timer is currently in its high or low half-cycle.
For CGA raster interrupts, 0x34 (Mode 2) is strictly preferred because the PIC (8259A) only triggers IRQ0 on the rising edge of OUT0—so having a single, uniform countdown cycle of N ticks avoids the half-cycle ambiguity of Mode 3.
If you're writing the ISR or debugging a timer issue, let me know if you'd like to cover:
Reprogramming the PIT mid-frame without missing or double-firing an IRQ0Reading back the live PIT counter (latching via 0x00) to measure exact CPU cycle counts between raster lines



The IBM PC uses an Intel 8253 (or 8254 in the PC/AT) Programmable Interval Timer (PIT) with three independent 16-bit counter channels. All three channels share a base input clock of 1.193182 MHz (derived from the system's 14.31818 MHz crystal divided by 12) and are configured via the write-only Mode/Command register at I/O port 0x43. [1] (https://wiki.osdev.org/Programmable_Interval_Timer), [2] (https://en.wikipedia.org/wiki/Intel_8253), [3] (https://www.hardwarebook.info/IBM_PC_Support_Chips)

Channel Roles and Wiring

• Channel 0 (0x40) — System Timer. Wired directly to IRQ 0 on the 8259A PIC (INT 08h), with its gate tied high (+5V). The BIOS initializes it to Mode 3 (square wave) with a divisor of 65,536 (0x0000), producing the standard ~18.2 Hz system clock tick. [1] (http://www.osdever.net/bkerndev/Docs/pit.htm), [2] (https://en.wikipedia.org/wiki/Intel_8253), [3] (https://www.hardwarebook.info/IBM_PC_Support_Chips)
• Channel 1 (0x41) — DRAM Refresh. Wired to the DMA controller's DREQ 0 line to trigger memory refresh cycles, with its gate tied high. The BIOS programs it in Mode 2 (rate generator) with a divisor of 18 (0x12), generating a refresh request roughly every 15.09 µs (~66.2 kHz). (Note: Modifying this channel on early PCs corrupts system RAM; on modern systems, it is obsolete or non-existent.) [1] (https://book.martypc.net/support-chips/timer-8253), [2] (https://wiki.osdev.org/Programmable_Interval_Timer), [3] (https://www.hardwarebook.info/IBM_PC_Support_Chips)
• Channel 2 (0x42) — PC Speaker & Cassette. Controlled via Port 0x61 (8255 PPI Port B). Bit 0 of port 0x61 drives Channel 2's GATE pin (enabling/disabling counting), while Bit 1 is ANDed with Channel 2's OUT pin to drive the speaker. On the original IBM 5150, its output also feeds the cassette data interface. [1] (https://www.hardwarebook.info/IBM_PC_Support_Chips), [2] (https://book.martypc.net/support-chips/timer-8253)
(For deeper programming details, see the OSDev Wiki PIT Reference and Bran's PIT Tutorial.)

Hardware Summary


Channel	I/O Port	Gate Control	Output Destination	Default Divisor & Rate
Channel 0	0x40	Tied High (+5V)	8259A PIC IRQ 0	65,536 (~18.2065 Hz)
Channel 1	0x41	Tied High (+5V)	DMA DREQ 0 (DRAM Refresh)	18 (~66.288 kHz / 15.09 µs)
Channel 2	0x42	Port 0x61, Bit 0	PC Speaker (via Port 0x61, Bit 1) & Cassette	Variable (Mode 3 square wave)

Are you looking to program one of these channels (such as setting up IRQ 0 timing, generating PC speaker audio, or using Channel 2 as a stopwatch)? Let me know your goal and target environment, and I can provide the exact port I/O sequence or assembly code.


The Intel 8253/8254 PIT supports six operating modes (Modes 0 through 5), configured via bits 1–3 of the Mode/Command register at port 0x43. While Modes 2 and 3 handle periodic timing, the remaining modes provide one-shot delays, strobes, and hardware-triggered pulses.

The 6 PIT Operating Modes

• Mode 0 — Interrupt on Terminal Count: A one-shot countdown timer. OUT goes low immediately when the mode is set, counts down once the count is loaded, and transitions high when it hits 0, staying high until reprogrammed. (Used for precise one-shot IRQ 0 delays or PWM PC speaker audio—often called "RealSound".)
• Mode 1 — Hardware Retriggerable One-Shot: Similar to Mode 0, except OUT starts high and only goes low on the clock pulse after a rising edge on the GATE input. OUT stays low for N ticks, then returns high. (Only usable on Channel 2 in the IBM PC, as Channels 0 and 1 have their GATE pins permanently tied to +5V.)
• Mode 2 — Rate Generator: A periodic pulse generator. OUT stays high for N - 1 ticks, drops low for 1 input clock cycle (~838 ns) when the counter reaches 1, and automatically reloads N. (Used for DRAM refresh on Channel 1 and high-precision periodic IRQs on Channel 0.)
• Mode 3 — Square Wave Generator: A periodic 50% duty-cycle clock. OUT stays high for the first half of the count and drops low for the second half, automatically reloading. (For odd divisors, OUT is high for (N+1)/2 ticks and low for (N-1)/2 ticks. Default mode for Channel 0 and PC speaker tones on Channel 2.)
• Mode 4 — Software Triggered Strobe: A one-shot strobe triggered by writing the count. OUT stays high while counting down from N, drops low for 1 input clock cycle (~838 ns) when it reaches 0, and returns high. It does not reload automatically.
• Mode 5 — Hardware Triggered Strobe: Identical to Mode 4, except the countdown does not start when the count is written—it waits for a rising edge on the GATE input. Once triggered, it counts down N ticks and emits a single 1-clock low pulse. (Like Mode 1, only usable on Channel 2 on an IBM PC.)
(For timing diagrams and edge-case behaviors, see the OSDev Wiki PIT Modes Reference and the Intel 8254 Datasheet.)

Mode Comparison Summary


Mode	Name	Trigger	Periodic?	Output (OUT) Waveform	PC Hardware Note
0	Interrupt on Terminal Count	Software (count load)	No	Low during count → stays High at 0	Great for one-shot IRQs & PWM audio
1	Hardware Retriggerable One-Shot	Hardware (GATE \(\uparrow \))	No	High → Low for N ticks → stays High	Channel 2 only (GATE is Bit 0 of 0x61)
2	Rate Generator	Software (count load)	Yes	High for N-1 ticks → Low for 1 tick	Best for exact periodic IRQ 0 rates
3	Square Wave Generator	Software (count load)	Yes	High for N/2 ticks → Low for N/2 ticks	Default BIOS mode for Ch 0 & Ch 2
4	Software Triggered Strobe	Software (count load)	No	High during count → Low for 1 tick at 0	One-shot 838 ns pulse
5	Hardware Triggered Strobe	Hardware (GATE \(\uparrow \))	No	High after GATE \(\uparrow \) → Low for 1 tick at 0	Channel 2 only (GATE is Bit 0 of 0x61)

Mode Comparison SummaryExport to Sheets
(Note: Bits 1–3 of port 0x43 accept values 000–101 for Modes 0–5; binary 110 and 111 are aliases for Modes 2 and 3, respectively, for compatibility with the earlier 8253.)
Are you exploring one of these modes for a specific technique (like Mode 0 one-shot raster interrupts, Mode 0 PWM speaker playback, or polling Channel 2 without IRQs)? Let me know what you're building and I can share the exact 0x43 command bytes and edge-case gotchas.
