megafast.com: megafast.asm
	nasm -f bin megafast.asm -o megafast.com -l megafast.lst

.PHONY: clean
clean:
	rm -f megafast.com megafast.lst

install: megafast.com
	mcopy -o -i ~/Emulators/86Box/Images/giochetti.img megafast.com :: 
