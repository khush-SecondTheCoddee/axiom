/// Minimal static ELF64 executable builder for Linux x86-64.
/// Emits a zero-dependency standalone binary with zero external linker/libc needed.
pub const BASE_VADDR: u64 = 0x0040_0000;
pub const BSS_VADDR: u64 = 0x0060_0000;
pub const BSS_SIZE: u64 = 16 * 1024 * 1024; // 16 MiB virtual RW bump-arena (0 bytes on disk)

const ELF_HDR_SIZE: usize = 64;
const PHDR_SIZE: usize = 56;
const NUM_PHDRS: usize = 2; // 1: RX code+rodata, 2: RW zero-initialized arena (.bss)
pub const CODE_OFFSET: usize = ELF_HDR_SIZE + PHDR_SIZE * NUM_PHDRS; // 176 (0xB0)
pub const CODE_VADDR: u64 = BASE_VADDR + CODE_OFFSET as u64;

pub fn build_elf64(text_and_rodata: &[u8], entry_offset: usize) -> Vec<u8> {
    let total_file_size = CODE_OFFSET + text_and_rodata.len();
    let entry_vaddr = CODE_VADDR + entry_offset as u64;

    let mut out = Vec::with_capacity(total_file_size);

    // --- ELF64 Header (64 bytes) ---
    out.extend_from_slice(&[0x7f, b'E', b'L', b'F']); // e_ident[EI_MAG]
    out.push(2); // EI_CLASS = ELFCLASS64
    out.push(1); // EI_DATA = ELFDATA2LSB (little endian)
    out.push(1); // EI_VERSION = EV_CURRENT
    out.push(0); // EI_OSABI = ELFOSABI_NONE (System V)
    out.extend_from_slice(&[0u8; 8]); // padding

    out.extend_from_slice(&2u16.to_le_bytes()); // e_type = ET_EXEC
    out.extend_from_slice(&62u16.to_le_bytes()); // e_machine = EM_X86_64
    out.extend_from_slice(&1u32.to_le_bytes()); // e_version = EV_CURRENT
    out.extend_from_slice(&entry_vaddr.to_le_bytes()); // e_entry
    out.extend_from_slice(&(ELF_HDR_SIZE as u64).to_le_bytes()); // e_phoff
    out.extend_from_slice(&0u64.to_le_bytes()); // e_shoff (none needed)
    out.extend_from_slice(&0u32.to_le_bytes()); // e_flags
    out.extend_from_slice(&(ELF_HDR_SIZE as u16).to_le_bytes()); // e_ehsize
    out.extend_from_slice(&(PHDR_SIZE as u16).to_le_bytes()); // e_phentsize
    out.extend_from_slice(&(NUM_PHDRS as u16).to_le_bytes()); // e_phnum
    out.extend_from_slice(&0u16.to_le_bytes()); // e_shentsize
    out.extend_from_slice(&0u16.to_le_bytes()); // e_shnum
    out.extend_from_slice(&0u16.to_le_bytes()); // e_shstrndx

    // --- Program Header 0: PT_LOAD (RX code + rodata) ---
    out.extend_from_slice(&1u32.to_le_bytes()); // p_type = PT_LOAD
    out.extend_from_slice(&5u32.to_le_bytes()); // p_flags = PF_R | PF_X
    out.extend_from_slice(&0u64.to_le_bytes()); // p_offset
    out.extend_from_slice(&BASE_VADDR.to_le_bytes()); // p_vaddr
    out.extend_from_slice(&BASE_VADDR.to_le_bytes()); // p_paddr
    out.extend_from_slice(&(total_file_size as u64).to_le_bytes()); // p_filesz
    out.extend_from_slice(&(total_file_size as u64).to_le_bytes()); // p_memsz
    out.extend_from_slice(&0x1000u64.to_le_bytes()); // p_align

    // --- Program Header 1: PT_LOAD (RW zero-init bump arena, 0 file bytes) ---
    out.extend_from_slice(&1u32.to_le_bytes()); // p_type = PT_LOAD
    out.extend_from_slice(&6u32.to_le_bytes()); // p_flags = PF_R | PF_W
    out.extend_from_slice(&0u64.to_le_bytes()); // p_offset
    out.extend_from_slice(&BSS_VADDR.to_le_bytes()); // p_vaddr
    out.extend_from_slice(&BSS_VADDR.to_le_bytes()); // p_paddr
    out.extend_from_slice(&0u64.to_le_bytes()); // p_filesz
    out.extend_from_slice(&BSS_SIZE.to_le_bytes()); // p_memsz
    out.extend_from_slice(&0x1000u64.to_le_bytes()); // p_align

    debug_assert_eq!(out.len(), CODE_OFFSET);
    out.extend_from_slice(text_and_rodata);
    out
}
