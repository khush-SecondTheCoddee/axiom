AS = as
LD = ld
ASFLAGS = --64
LDFLAGS = -nostdlib -static -z noexecstack

OBJS = asm/rt_syscalls.o asm/checks_table.o asm/lexer.o asm/checker.o asm/human.o asm/codegen.o asm/codegen_arm64.o asm/main.o

.PHONY: all clean test

all: axiom

axiom: $(OBJS)
	$(LD) $(LDFLAGS) -o $@ $(OBJS)

%.o: %.s
	$(AS) $(ASFLAGS) -o $@ $<

test: axiom
	bash tests/verify_asm.sh
	bash tests/audit_regression.sh

clean:
	rm -f $(OBJS) axiom
