LEVELS := LEVEL1.BIN LEVEL2.BIN LEVEL3.BIN LEVEL4.BIN

megafast.com: megafast.asm version.txt sprites.asm utility.asm graphics.asm debug.asm sounds.asm highscores.asm rungine.asm animation.asm sequences.asm level_format.inc level_loader.asm | $(LEVELS)
	echo $$(($$(cat version.txt) + 1)) > version.txt
	nasm -f bin -DMEGAFAST_VERSION=$$(cat version.txt) megafast.asm -o megafast.com -l megafast.lst

LEVEL%.BIN: level%.asm level_format.inc runbook%.asm images/terrain%.asm images/terrain-lunar-tile%.asm
	nasm -f bin $< -o $@

version.txt:
	echo 0 > version.txt

.PHONY: clean
clean:
	rm -f megafast.com megafast.lst $(LEVELS)

install: megafast.com $(LEVELS)
	mcopy -o -i ~/Emulators/86Box/Images/giochetti.img megafast.com $(LEVELS) ::
	cp megafast.com $(LEVELS) dist/

scancode.com: scancode.asm
	nasm -f bin scancode.asm -o scancode.com -l scancode.lst
