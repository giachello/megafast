megafast.com: megafast.asm version.txt sprites.asm utility.asm highscores.asm rungine.asm runbook.asm animation.asm sequences.asm images/terrain.asm images/terrain-lunar-tile.asm
	echo $$(($$(cat version.txt) + 1)) > version.txt
	nasm -f bin -DMEGAFAST_VERSION=$$(cat version.txt) megafast.asm -o megafast.com -l megafast.lst

version.txt: 
	echo 0 > version.txt

.PHONY: clean
clean:
	rm -f megafast.com megafast.lst

install: megafast.com
	mcopy -o -i ~/Emulators/86Box/Images/giochetti.img megafast.com :: 
	cp megafast.com dist/

scancode.com: scancode.asm
	nasm -f bin scancode.asm -o scancode.com -l scancode.lst
