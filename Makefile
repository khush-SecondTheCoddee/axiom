AS = as
LD = ld
ASFLAGS = --64
LDFLAGS = -nostdlib -static -z noexecstack

OBJS = asm/rt_syscalls.o asm/checks_table.o asm/lexer.o asm/modules.o asm/fmt.o asm/ast.o asm/checker.o asm/human.o asm/std_rt.o asm/tls13_rt.o asm/ui_rt.o asm/axfm_fb_rt.o asm/axfm_fb_arm64_blob.o asm/codegen_so.o asm/ext.o asm/codegen_lang.o asm/codegen.o asm/codegen_arm64_v6.o asm/codegen_arm64.o asm/codegen_wasm_v6.o asm/codegen_wasm.o asm/codegen_extra.o asm/codegen_ffi.o asm/debug_elf.o asm/lsp.o asm/main.o

.PHONY: all clean test fuzz

all: axiom

axiom: $(OBJS)
	$(LD) $(LDFLAGS) -o $@ $(OBJS)

%.o: %.s
	$(AS) $(ASFLAGS) -o $@ $<

test: axiom
	bash tests/verify_asm.sh
	bash tests/audit_regression.sh
	bash tests/v3_regression.sh
	bash tests/v4_regression.sh
	bash tests/v5_regression.sh
	bash tests/v6_regression.sh
	bash tests/v7_regression.sh
	bash tests/v8_regression.sh

fuzz: axiom
	bash tests/fuzz.sh

clean:
	rm -f $(OBJS) axiom
