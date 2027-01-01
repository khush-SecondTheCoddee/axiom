use std::collections::HashMap;
use crate::elf64::CODE_VADDR;

/// x86-64 general-purpose register indices.
pub const RAX: u8 = 0;
pub const RCX: u8 = 1;
pub const RDX: u8 = 2;
pub const RBX: u8 = 3;
pub const RSP: u8 = 4;
pub const RBP: u8 = 5;
pub const RSI: u8 = 6;
pub const RDI: u8 = 7;
pub const R8: u8 = 8;
pub const R9: u8 = 9;
pub const R10: u8 = 10;
pub const R11: u8 = 11;
pub const R12: u8 = 12;
pub const R13: u8 = 13;

#[derive(Debug, Clone, Copy)]
pub enum Cond {
    E,
    Ne,
    L,
    Le,
    G,
    Ge,
    O,
}

impl Cond {
    fn set_op(self) -> u8 {
        match self {
            Cond::E => 0x94,
            Cond::Ne => 0x95,
            Cond::L => 0x9C,
            Cond::Le => 0x9E,
            Cond::G => 0x9F,
            Cond::Ge => 0x9D,
            Cond::O => 0x90,
        }
    }

    fn jcc_op(self) -> u8 {
        match self {
            Cond::E => 0x84,
            Cond::Ne => 0x85,
            Cond::L => 0x8C,
            Cond::Le => 0x8E,
            Cond::G => 0x8F,
            Cond::Ge => 0x8D,
            Cond::O => 0x80,
        }
    }
}

/// Pure-Rust x86-64 machine code emitter with label & absolute rodata patch support.
pub struct Asm {
    pub code: Vec<u8>,
    pub rodata: Vec<u8>,
    labels: HashMap<String, usize>,
    rodata_labels: HashMap<String, usize>,
    rel_patches: Vec<(usize, String)>,  // offset of rel32, target label
    abs_patches: Vec<(usize, String)>,  // offset of imm64, rodata label
    str_dedup: HashMap<String, String>,
    next_str_id: usize,
    next_lbl_id: usize,
}

impl Asm {
    pub fn new() -> Self {
        Self {
            code: Vec::with_capacity(4096),
            rodata: Vec::with_capacity(1024),
            labels: HashMap::new(),
            rodata_labels: HashMap::new(),
            rel_patches: Vec::new(),
            abs_patches: Vec::new(),
            str_dedup: HashMap::new(),
            next_str_id: 0,
            next_lbl_id: 0,
        }
    }

    pub fn fresh_label(&mut self, prefix: &str) -> String {
        let id = self.next_lbl_id;
        self.next_lbl_id += 1;
        format!("{}_{}", prefix, id)
    }

    pub fn bind(&mut self, label: &str) {
        self.labels.insert(label.to_string(), self.code.len());
    }

    pub fn label_offset(&self, label: &str) -> Option<usize> {
        self.labels.get(label).copied()
    }

    pub fn intern_cstr(&mut self, s: &str) -> String {
        if let Some(existing) = self.str_dedup.get(s) {
            return existing.clone();
        }
        let lbl = format!("__ro_{}", self.next_str_id);
        self.next_str_id += 1;
        let off = self.rodata.len();
        self.rodata.extend_from_slice(s.as_bytes());
        self.rodata.push(0); // NUL terminator
        self.rodata_labels.insert(lbl.clone(), off);
        self.str_dedup.insert(s.to_string(), lbl.clone());
        lbl
    }

    pub fn finalize(mut self) -> Result<Vec<u8>, String> {
        // Align rodata right after code on 8-byte boundary
        while self.code.len() % 8 != 0 {
            self.code.push(0x90); // nop
        }
        let rodata_start = self.code.len();
        self.code.extend_from_slice(&self.rodata);

        // Apply rel32 branch/call patches
        for (patch_off, target) in self.rel_patches {
            let target_off = *self
                .labels
                .get(&target)
                .ok_or_else(|| format!("unresolved native label `{}`", target))?;
            let next_ip = patch_off + 4;
            let rel = (target_off as i64) - (next_ip as i64);
            let bytes = (rel as i32).to_le_bytes();
            self.code[patch_off..patch_off + 4].copy_from_slice(&bytes);
        }

        // Apply imm64 rodata virtual address patches
        for (patch_off, ro_lbl) in self.abs_patches {
            let ro_off = *self
                .rodata_labels
                .get(&ro_lbl)
                .ok_or_else(|| format!("unresolved rodata label `{}`", ro_lbl))?;
            let vaddr = CODE_VADDR + (rodata_start + ro_off) as u64;
            self.code[patch_off..patch_off + 8].copy_from_slice(&vaddr.to_le_bytes());
        }

        Ok(self.code)
    }

    #[inline]
    fn rex(w: u8, r: u8, x: u8, b: u8) -> u8 {
        0x40 | (w << 3) | (r << 2) | (x << 1) | b
    }

    #[inline]
    fn modrm(md: u8, reg: u8, rm: u8) -> u8 {
        (md << 6) | ((reg & 7) << 3) | (rm & 7)
    }

    pub fn emit(&mut self, bytes: &[u8]) {
        self.code.extend_from_slice(bytes);
    }

    pub fn push(&mut self, r: u8) {
        if r >= 8 {
            self.code.push(0x41);
        }
        self.code.push(0x50 + (r & 7));
    }

    pub fn pop(&mut self, r: u8) {
        if r >= 8 {
            self.code.push(0x41);
        }
        self.code.push(0x58 + (r & 7));
    }

    pub fn ret(&mut self) {
        self.code.push(0xC3);
    }

    pub fn syscall(&mut self) {
        self.emit(&[0x0F, 0x05]);
    }

    pub fn mov_rr(&mut self, dst: u8, src: u8) {
        if dst == src {
            return;
        }
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x89, Self::modrm(3, src, dst)]);
    }

    pub fn mov_ri64(&mut self, dst: u8, imm: i64) {
        if imm == 0 {
            self.xor_rr(dst, dst);
            return;
        }
        self.emit(&[Self::rex(1, 0, 0, dst >> 3), 0xB8 + (dst & 7)]);
        self.emit(&imm.to_le_bytes());
    }

    pub fn mov_ru64(&mut self, dst: u8, imm: u64) {
        self.emit(&[Self::rex(1, 0, 0, dst >> 3), 0xB8 + (dst & 7)]);
        self.emit(&imm.to_le_bytes());
    }

    pub fn mov_r_rodata(&mut self, dst: u8, ro_label: &str) {
        self.emit(&[Self::rex(1, 0, 0, dst >> 3), 0xB8 + (dst & 7)]);
        let patch_off = self.code.len();
        self.emit(&0u64.to_le_bytes());
        self.abs_patches.push((patch_off, ro_label.to_string()));
    }

    pub fn store_rbp(&mut self, disp: i32, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, 0), 0x89, Self::modrm(2, src, RBP)]);
        self.emit(&disp.to_le_bytes());
    }

    pub fn load_rbp(&mut self, dst: u8, disp: i32) {
        self.emit(&[Self::rex(1, dst >> 3, 0, 0), 0x8B, Self::modrm(2, dst, RBP)]);
        self.emit(&disp.to_le_bytes());
    }

    pub fn lea_rbp(&mut self, dst: u8, disp: i32) {
        self.emit(&[Self::rex(1, dst >> 3, 0, 0), 0x8D, Self::modrm(2, dst, RBP)]);
        self.emit(&disp.to_le_bytes());
    }

    pub fn add_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x01, Self::modrm(3, src, dst)]);
    }

    pub fn sub_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x29, Self::modrm(3, src, dst)]);
    }

    pub fn imul_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, dst >> 3, 0, src >> 3), 0x0F, 0xAF, Self::modrm(3, dst, src)]);
    }

    pub fn add_ri32(&mut self, dst: u8, imm: i32) {
        self.emit(&[Self::rex(1, 0, 0, dst >> 3), 0x81, Self::modrm(3, 0, dst)]);
        self.emit(&imm.to_le_bytes());
    }

    pub fn sub_ri32(&mut self, dst: u8, imm: i32) {
        self.emit(&[Self::rex(1, 0, 0, dst >> 3), 0x81, Self::modrm(3, 5, dst)]);
        self.emit(&imm.to_le_bytes());
    }

    pub fn add_rsp(&mut self, imm: i32) {
        if imm != 0 {
            self.add_ri32(RSP, imm);
        }
    }

    pub fn sub_rsp(&mut self, imm: i32) {
        if imm != 0 {
            self.sub_ri32(RSP, imm);
        }
    }

    pub fn and_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x21, Self::modrm(3, src, dst)]);
    }

    pub fn or_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x09, Self::modrm(3, src, dst)]);
    }

    pub fn xor_rr(&mut self, dst: u8, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, dst >> 3), 0x31, Self::modrm(3, src, dst)]);
    }

    pub fn shl_rax_cl(&mut self) {
        self.emit(&[0x48, 0xD3, 0xE0]);
    }

    pub fn sar_rax_cl(&mut self) {
        self.emit(&[0x48, 0xD3, 0xF8]);
    }

    pub fn neg(&mut self, r: u8) {
        self.emit(&[Self::rex(1, 0, 0, r >> 3), 0xF7, Self::modrm(3, 3, r)]);
    }

    pub fn not(&mut self, r: u8) {
        self.emit(&[Self::rex(1, 0, 0, r >> 3), 0xF7, Self::modrm(3, 2, r)]);
    }

    pub fn cqo(&mut self) {
        self.emit(&[0x48, 0x99]);
    }

    pub fn idiv(&mut self, divisor: u8) {
        self.emit(&[Self::rex(1, 0, 0, divisor >> 3), 0xF7, Self::modrm(3, 7, divisor)]);
    }

    pub fn cmp_rr(&mut self, a: u8, b: u8) {
        self.emit(&[Self::rex(1, b >> 3, 0, a >> 3), 0x39, Self::modrm(3, b, a)]);
    }

    pub fn test_rr(&mut self, a: u8, b: u8) {
        self.emit(&[Self::rex(1, b >> 3, 0, a >> 3), 0x85, Self::modrm(3, b, a)]);
    }

    pub fn setcc_rax(&mut self, cond: Cond) {
        self.emit(&[0x0F, cond.set_op(), 0xC0]); // setcc al
        self.emit(&[0x48, 0x0F, 0xB6, 0xC0]);    // movzx rax, al
    }

    pub fn jmp(&mut self, label: &str) {
        self.code.push(0xE9);
        let patch_off = self.code.len();
        self.emit(&0i32.to_le_bytes());
        self.rel_patches.push((patch_off, label.to_string()));
    }

    pub fn jcc(&mut self, cond: Cond, label: &str) {
        self.emit(&[0x0F, cond.jcc_op()]);
        let patch_off = self.code.len();
        self.emit(&0i32.to_le_bytes());
        self.rel_patches.push((patch_off, label.to_string()));
    }

    pub fn call(&mut self, label: &str) {
        self.code.push(0xE8);
        let patch_off = self.code.len();
        self.emit(&0i32.to_le_bytes());
        self.rel_patches.push((patch_off, label.to_string()));
    }

    /// Store byte AL to [reg].
    pub fn store_byte_ptr(&mut self, ptr_reg: u8, src_byte_reg: u8) {
        if ptr_reg >= 8 || src_byte_reg >= 4 {
            self.code.push(Self::rex(0, src_byte_reg >> 3, 0, ptr_reg >> 3));
        }
        self.code.push(0x88);
        self.code.push(Self::modrm(0, src_byte_reg, ptr_reg));
    }

    /// Load unsigned byte [ptr_reg] into RAX (zero-extended).
    pub fn load_u8_to_rax(&mut self, ptr_reg: u8) {
        self.emit(&[Self::rex(1, 0, 0, ptr_reg >> 3), 0x0F, 0xB6, Self::modrm(0, RAX, ptr_reg)]);
    }

    /// Load 64-bit word [base + disp32] into dst.
    pub fn load_mem64(&mut self, dst: u8, base: u8, disp: i32) {
        self.emit(&[Self::rex(1, dst >> 3, 0, base >> 3), 0x8B, Self::modrm(2, dst, base)]);
        if (base & 7) == RSP {
            self.code.push(0x24); // SIB required for RSP/R12 base
        }
        self.emit(&disp.to_le_bytes());
    }

    /// Store 64-bit word src into [base + disp32].
    pub fn store_mem64(&mut self, base: u8, disp: i32, src: u8) {
        self.emit(&[Self::rex(1, src >> 3, 0, base >> 3), 0x89, Self::modrm(2, src, base)]);
        if (base & 7) == RSP {
            self.code.push(0x24); // SIB required for RSP/R12 base
        }
        self.emit(&disp.to_le_bytes());
    }
}
