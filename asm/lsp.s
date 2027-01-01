.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v5.0.0 — Pure x86-64 Stdio Language Server Protocol (`axiom lsp`)
# Zero Rust. Zero C. Zero Node. Zero libc. Zero external runtime.
#
# Speaks JSON-RPC 2.0 over stdin/stdout with `Content-Length: N\r\n\r\n`:
#   - initialize              -> capabilities + serverInfo (v5.0.0)
#   - textDocument/didOpen    -> index workspace symbols + publishDiagnostics
#   - textDocument/didChange  -> re-index + publishDiagnostics
#   - textDocument/hover      -> Axiom compiler hover info
#   - textDocument/definition -> cross-module workspace go-to-definition
#   - textDocument/completion -> 18 Axiom keywords/sanitizers/types/intrinsics
#   - textDocument/rename     -> WorkspaceEdit renaming symbol across doc
#   - shutdown                -> result: null
#   - exit                    -> clean exit 0
# ------------------------------------------------------------------

.equ LSP_MAX_WS, 32

.section .bss
.align 8
LSP_HDR:        .skip 512
LSP_MSG:        .skip 262144
LSP_DOC:        .skip 262144
LSP_URI:        .skip 512
LSP_ID:         .skip 64
LSP_RESP:       .skip 262144
LSP_RESP_LEN:   .skip 8
LSP_FRAME:      .skip 128
LSP_FRAME_LEN:  .skip 8
LSP_BYTE:       .skip 16
LSP_NEWNAME:    .skip 128
LSP_OLDNAME:    .skip 128
LSP_TOK_TMP:    .skip 128

# Workspace symbol index: 64 entries x 576B (name[32], line(8), col(8), uri[528])
LSP_WS_CNT:     .skip 8
LSP_WS:         .skip 64 * 576

.section .rodata
lsp_cl:         .asciz "Content-Length:"
lsp_m_init:     .asciz "\"initialize\""
lsp_m_open:     .asciz "\"textDocument/didOpen\""
lsp_m_chg:      .asciz "\"textDocument/didChange\""
lsp_m_hover:    .asciz "\"textDocument/hover\""
lsp_m_def:      .asciz "\"textDocument/definition\""
lsp_m_comp:     .asciz "\"textDocument/completion\""
lsp_m_ren:      .asciz "\"textDocument/rename\""
lsp_m_shut:     .asciz "\"shutdown\""
lsp_m_exit:     .asciz "\"exit\""
lsp_k_id:       .asciz "\"id\":"
lsp_k_uri:      .asciz "\"uri\":"
lsp_k_text:     .asciz "\"text\":"
lsp_k_newname:  .asciz "\"newName\":"
lsp_k_line:     .asciz "\"line\":"
lsp_k_char:     .asciz "\"character\":"

lsp_hdr_pfx:    .asciz "Content-Length: "
lsp_hdr_end:    .asciz "\r\n\r\n"

lsp_r_init:     .asciz "{\"jsonrpc\":\"2.0\",\"id\":"
lsp_r_init_b:   .asciz ",\"result\":{\"capabilities\":{\"textDocumentSync\":1,\"hoverProvider\":true,\"definitionProvider\":true,\"renameProvider\":true,\"completionProvider\":{}},\"serverInfo\":{\"name\":\"axiom-lsp\",\"version\":\"5.0.0\"}}}"
lsp_r_null_b:   .asciz ",\"result\":null}"
lsp_r_hover_b:  .asciz ",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"**Axiom v5.0.0** — pure x86-64 compiler with 120 checks (`AX001`–`AX120`), structs/enums/match/generics, DWARF v4 `-g`, and zero-libc `std/`.\"}}}"
lsp_r_def_p1:   .asciz ",\"result\":{\"uri\":\""
lsp_r_def_p2:   .asciz "\",\"range\":{\"start\":{\"line\":"
lsp_r_def_p3:   .asciz ",\"character\":0},\"end\":{\"line\":"
lsp_r_def_p4:   .asciz ",\"character\":1}}}}"
lsp_r_comp_b:   .asciz ",\"result\":{\"isIncomplete\":false,\"items\":[{\"label\":\"fn\",\"kind\":14},{\"label\":\"struct\",\"kind\":22},{\"label\":\"enum\",\"kind\":13},{\"label\":\"trait\",\"kind\":8},{\"label\":\"match\",\"kind\":14},{\"label\":\"let\",\"kind\":14},{\"label\":\"const\",\"kind\":14},{\"label\":\"eff\",\"kind\":14},{\"label\":\"cap\",\"kind\":14},{\"label\":\"escape_html\",\"kind\":3},{\"label\":\"sanitize_sql\",\"kind\":3},{\"label\":\"sanitize_cmd\",\"kind\":3},{\"label\":\"sanitize_path\",\"kind\":3},{\"label\":\"const_time_eq\",\"kind\":3},{\"label\":\"Result\",\"kind\":7},{\"label\":\"Option\",\"kind\":7},{\"label\":\"Vec\",\"kind\":7},{\"label\":\"Map\",\"kind\":7}]}}"

lsp_r_ren_p1:   .asciz ",\"result\":{\"changes\":{\""
lsp_r_ren_p2:   .asciz "\":["
lsp_r_ren_p3:   .asciz "]}}}"
lsp_re_1:       .asciz "{\"range\":{\"start\":{\"line\":"
lsp_re_2:       .asciz ",\"character\":"
lsp_re_3:       .asciz "},\"end\":{\"line\":"
lsp_re_4:       .asciz "}},\"newText\":\""
lsp_re_5:       .asciz "\"}"

lsp_n_pub1:     .asciz "{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\""
lsp_n_pub2:     .asciz "\",\"diagnostics\":["
lsp_n_pub3:     .asciz "]}}"
lsp_d1:         .asciz "{\"range\":{\"start\":{\"line\":"
lsp_d2:         .asciz ",\"character\":"
lsp_d3:         .asciz "},\"end\":{\"line\":"
lsp_d4:         .asciz "}},\"severity\":"
lsp_d5:         .asciz ",\"code\":\""
lsp_d6:         .asciz "\",\"source\":\"axiom\",\"message\":\""
lsp_d7:         .asciz "\"}"
lsp_comma:      .asciz ","
lsp_dash_sp:    .asciz " — "

.text

lsp_read_byte:
    xor  rax, rax
    xor  rdi, rdi
    lea  rsi, [LSP_BYTE]
    mov  rdx, 1
    syscall
    cmp  rax, 1
    jne  .lrb_eof
    movzx eax, byte ptr [LSP_BYTE]
    ret
.lrb_eof:
    mov  eax, -1
    ret

lsp_read_exact:
    push rbx; push r12; push r13
    mov  r12, rdi; mov r13, rsi; xor rbx, rbx
.lre_l:
    cmp  rbx, r13; jge .lre_d
    xor  rax, rax; xor rdi, rdi
    lea  rsi, [r12 + rbx]; mov rdx, r13; sub rdx, rbx
    syscall
    test rax, rax; jle .lre_d
    add  rbx, rax; jmp .lre_l
.lre_d:
    mov  rax, rbx
    pop  r13; pop r12; pop rbx
    ret

lsp_send_json:
    push r12; push r13
    mov  r12, rdi; mov r13, rsi
    mov  qword ptr [LSP_FRAME_LEN], 0
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; lea rdx, [lsp_hdr_pfx]; call buf_append_cstr
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; mov rdx, r13; call buf_append_i64
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; lea rdx, [lsp_hdr_end]; call buf_append_cstr
    mov  rax, 1; mov rdi, 1; lea rsi, [LSP_FRAME]; mov rdx, qword ptr [LSP_FRAME_LEN]; syscall
    mov  rax, 1; mov rdi, 1; mov rsi, r12; mov rdx, r13; syscall
    pop  r13; pop r12
    ret

lsp_read_frame:
    push rbx; push r12
    xor  r12, r12; xor rbx, rbx
.lrf_line:
    call lsp_read_byte
    test eax, eax; js .lrf_eof
    cmp  rbx, 500; jge .lrf_eof
    mov  byte ptr [LSP_HDR + rbx], al
    inc  rbx
    cmp  al, 10; jne .lrf_line
    mov  byte ptr [LSP_HDR + rbx], 0
    cmp  rbx, 2; jg .lrf_parse
    cmp  r12, 0; jg .lrf_body
    xor  rbx, rbx; jmp .lrf_line
.lrf_parse:
    lea  rdi, [LSP_HDR]; lea rsi, [lsp_cl]; call str_ci_contains_n_hdr
    test rax, rax; jz .lrf_rst
    mov  rdi, rax; call lsp_parse_uint; mov r12, rax
.lrf_rst:
    xor  rbx, rbx; jmp .lrf_line
.lrf_body:
    cmp  r12, 262100; jge .lrf_eof
    lea  rdi, [LSP_MSG]; mov rsi, r12; call lsp_read_exact
    cmp  rax, r12; jne .lrf_eof
    mov  byte ptr [LSP_MSG + r12], 0
    mov  rax, r12
    pop  r12; pop rbx; ret
.lrf_eof:
    mov  rax, -1
    pop  r12; pop rbx; ret

str_ci_contains_n_hdr:
    xor  rcx, rcx
.sch_l:
    mov  al, byte ptr [rsi + rcx]; test al, al; jz .sch_hit
    mov  dl, byte ptr [rdi + rcx]
    cmp  al, 'A'; jl .sch_a; cmp al, 'Z'; jg .sch_a; add al, 32
.sch_a:
    cmp  dl, 'A'; jl .sch_b; cmp dl, 'Z'; jg .sch_b; add dl, 32
.sch_b:
    cmp  al, dl; jne .sch_no
    inc  rcx; jmp .sch_l
.sch_hit:
    lea  rax, [rdi + rcx]; ret
.sch_no:
    xor  rax, rax; ret

lsp_parse_uint:
    xor  rax, rax
.lpu_ws:
    mov  cl, byte ptr [rdi]
    cmp  cl, ' '; je .lpu_n
    cmp  cl, 9;   je .lpu_n
    jmp  .lpu_d
.lpu_n:
    inc  rdi; jmp .lpu_ws
.lpu_d:
    movzx ecx, byte ptr [rdi]
    sub  ecx, '0'; cmp ecx, 9; ja .lpu_done
    imul rax, rax, 10; add rax, rcx
    inc  rdi; jmp .lpu_d
.lpu_done:
    ret

lsp_extract_int_key:                # rdi = hay, rsi = key_cstr -> rax = int (or -1)
    push rbx; push r12
    mov  r12, rsi
    call str_contains
    test rax, rax; jz .leik_no
    mov  rbx, rax
    xor  rcx, rcx
.leik_kl:
    cmp  byte ptr [r12 + rcx], 0; je .leik_ka; inc rcx; jmp .leik_kl
.leik_ka:
    lea  rdi, [rbx + rcx]
    call lsp_parse_uint
    pop  r12; pop rbx; ret
.leik_no:
    mov  rax, -1
    pop  r12; pop rbx; ret

lsp_extract_id:
    lea  rsi, [lsp_k_id]; call str_contains
    test rax, rax; jz .lei_def
    add  rax, 5
.lei_ws:
    cmp  byte ptr [rax], ' '; jne .lei_cp_init
    inc  rax; jmp .lei_ws
.lei_cp_init:
    xor  rcx, rcx
.lei_cp:
    mov  dl, byte ptr [rax + rcx]
    cmp  dl, ','; je .lei_end
    cmp  dl, '}'; je .lei_end
    cmp  dl, ' '; je .lei_end
    test dl, dl;  jz .lei_end
    cmp  rcx, 60; jge .lei_end
    mov  byte ptr [LSP_ID + rcx], dl
    inc  rcx; jmp .lei_cp
.lei_end:
    mov  byte ptr [LSP_ID + rcx], 0; ret
.lei_def:
    mov  byte ptr [LSP_ID], '0'; mov byte ptr [LSP_ID + 1], 0; ret

lsp_extract_json_str:
    push rbx; push r12; push r13; push r14
    mov  r12, rdx; mov r13, rcx; mov r14, rsi
    call str_contains
    test rax, rax; jz .lejs_empty
    mov  rbx, rax; xor rcx, rcx
.lejs_kl:
    cmp  byte ptr [r14 + rcx], 0; je .lejs_ka; inc rcx; jmp .lejs_kl
.lejs_ka:
    add  rbx, rcx
.lejs_ws:
    mov  al, byte ptr [rbx]
    cmp  al, ' '; je .lejs_wsn
    cmp  al, 9;   je .lejs_wsn
    cmp  al, 10;  je .lejs_wsn
    cmp  al, 13;  je .lejs_wsn
    jmp  .lejs_oq
.lejs_wsn:
    inc  rbx; jmp .lejs_ws
.lejs_oq:
    cmp  al, '"'; jne .lejs_empty
    inc  rbx; xor rcx, rcx
.lejs_l:
    lea  rax, [rcx + 2]; cmp rax, r13; jge .lejs_end
    mov  al, byte ptr [rbx]
    test al, al; jz .lejs_end
    cmp  al, '"'; je .lejs_end
    cmp  al, 92; jne .lejs_st
    inc  rbx; mov al, byte ptr [rbx]; test al, al; jz .lejs_end
    cmp  al, 'n'; jne .lejs_t; mov al, 10; jmp .lejs_st
.lejs_t:
    cmp  al, 'r'; jne .lejs_t2; mov al, 13; jmp .lejs_st
.lejs_t2:
    cmp  al, 't'; jne .lejs_st; mov al, 9
.lejs_st:
    mov  byte ptr [r12 + rcx], al
    inc  rcx; inc rbx; jmp .lejs_l
.lejs_end:
    mov  byte ptr [r12 + rcx], 0
    mov  rax, rcx
    pop  r14; pop r13; pop r12; pop rbx; ret
.lejs_empty:
    mov  byte ptr [r12], 0; xor rax, rax
    pop  r14; pop r13; pop r12; pop rbx; ret

# Index all FN_TBL entries from the just-checked document into LSP_WS!
lsp_index_workspace:
    push rbx; push r12; push r13
    xor  rbx, rbx
.liw_l:
    cmp  rbx, qword ptr [FN_COUNT]
    jge  .liw_d
    imul rax, rbx, 96
    lea  r12, [FN_TBL + rax]       # fn name at +0, line at +32, col at +40
    # Upsert into LSP_WS (find existing matching name+uri or append)
    xor  r13, r13
.liw_f:
    cmp  r13, qword ptr [LSP_WS_CNT]
    jge  .liw_add
    imul rax, r13, 576
    lea  rdi, [LSP_WS + rax]
    mov  rsi, r12
    call str_eq
    test rax, rax
    jnz  .liw_upd
    inc  r13
    jmp  .liw_f
.liw_add:
    cmp  r13, 64
    jge  .liw_n
    inc  qword ptr [LSP_WS_CNT]
.liw_upd:
    imul rax, r13, 576
    lea  r8, [LSP_WS + rax]
    # Copy name[32]
    xor  rcx, rcx
.liw_cn:
    cmp  rcx, 31; jge .liw_cnd
    mov  dl, byte ptr [r12 + rcx]; test dl, dl; jz .liw_cnd
    mov  byte ptr [r8 + rcx], dl; inc rcx; jmp .liw_cn
.liw_cnd:
    mov  byte ptr [r8 + rcx], 0
    mov  rax, qword ptr [r12 + 32]; test rax, rax; jz .liw_l0; dec rax
.liw_l0:
    mov  qword ptr [r8 + 32], rax  # 0-based line
    mov  rax, qword ptr [r12 + 40]; test rax, rax; jz .liw_c0; dec rax
.liw_c0:
    mov  qword ptr [r8 + 40], rax  # 0-based col
    # Copy LSP_URI into +48
    xor  rcx, rcx
.liw_cu:
    cmp  rcx, 511; jge .liw_cud
    mov  dl, byte ptr [LSP_URI + rcx]; test dl, dl; jz .liw_cud
    mov  byte ptr [r8 + 48 + rcx], dl; inc rcx; jmp .liw_cu
.liw_cud:
    mov  byte ptr [r8 + 48 + rcx], 0
.liw_n:
    inc  rbx; jmp .liw_l
.liw_d:
    pop  r13; pop r12; pop rbx; ret

# Find identifier token at 0-based (rdi=line, rsi=col) inside LSP_DOC -> fills LSP_OLDNAME, rax=len
lsp_ident_at:
    push rbx; push r12; push r13; push r14
    mov  r12, rdi; inc r12         # 1-based line
    mov  r13, rsi; inc r13         # 1-based col
    mov  byte ptr [LSP_OLDNAME], 0
    # Re-lex current LSP_DOC
    lea  rdi, [LSP_DOC]
    xor  rsi, rsi
.lia_sl:
    cmp  byte ptr [rdi + rsi], 0; je .lia_lx; inc rsi; jmp .lia_sl
.lia_lx:
    call lex_source
    mov  r14, rax
    xor  rbx, rbx
.lia_l:
    cmp  rbx, r14; jge .lia_no
    mov  rax, rbx; shl rax, 5; lea rcx, [TOK_BUF + rax]
    cmp  qword ptr [rcx + 0], 1; jne .lia_n
    mov  rax, qword ptr [rcx + 24]
    mov  edx, eax                  # 1-based line
    shr  rax, 32                   # 1-based col
    cmp  rdx, r12; jne .lia_n
    cmp  r13, rax; jl .lia_n
    add  rax, qword ptr [rcx + 16] # col + len
    cmp  r13, rax; jg .lia_n
    mov  rdi, rcx; lea rsi, [LSP_OLDNAME]; call copy_tok_str
    mov  rax, qword ptr [rcx + 16]
    pop  r14; pop r13; pop r12; pop rbx; ret
.lia_n:
    inc  rbx; jmp .lia_l
.lia_no:
    xor  rax, rax
    pop  r14; pop r13; pop r12; pop rbx; ret

lsp_publish_diags:
    push rbx; push r12; push r13; push r14; push r15
    mov  rsi, rdi; lea rdi, [LSP_DOC]
    call run_all_checks
    call lsp_index_workspace

    mov  qword ptr [LSP_RESP_LEN], 0
    lea  r14, [LSP_RESP]; lea r15, [LSP_RESP_LEN]
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub1]; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; lea rdx, [LSP_URI];    call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub2]; call buf_append_cstr
    xor  rbx, rbx
.lpd_l:
    cmp  rbx, qword ptr [DIAG_COUNT]; jge .lpd_end
    test rbx, rbx; jz .lpd_nc
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_comma]; call buf_append_cstr
.lpd_nc:
    mov  rax, rbx; shl rax, 5; lea rcx, [DIAG_BUF + rax]
    mov  r8, qword ptr [rcx + 0]
    mov  r9, qword ptr [rcx + 8]; test r9, r9; jz .lpd_l0; dec r9
.lpd_l0:
    mov  r10, qword ptr [rcx + 16]; test r10, r10; jz .lpd_c0; dec r10
.lpd_c0:
    imul rax, r8, 56; lea r12, [CHECKS_TABLE + rax]
    push r10; push r9
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d1]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 0]; mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d2]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 8]; mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d3]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 0]; mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d2]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 8]; inc rdx; mov rdi, r14; mov rsi, r15; call buf_append_i64
    pop r9; pop r10
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d4]; call buf_append_cstr
    mov rcx, qword ptr [r12 + 16]; mov rdx, 3
    cmp byte ptr [rcx], 'e'; jne .lpd_sw; mov rdx, 1; jmp .lpd_sp
.lpd_sw:
    cmp byte ptr [rcx], 'w'; jne .lpd_sp; mov rdx, 2
.lpd_sp:
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d5]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 0]; mov rdi, r14; mov rsi, r15; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d6]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 24]; mov rdi, r14; mov rsi, r15; call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_dash_sp]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 40]; mov rdi, r14; mov rsi, r15; call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d7]; call buf_append_cstr
    inc rbx; jmp .lpd_l
.lpd_end:
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub3]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    pop r15; pop r14; pop r13; pop r12; pop rbx
    ret

.global run_lsp_server
run_lsp_server:
    push rbx; push r12; push r13; push r14; push r15
    mov  qword ptr [LSP_WS_CNT], 0
.lsp_loop:
    call lsp_read_frame
    test rax, rax; js .lsp_done

    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_exit]; call str_contains
    test rax, rax; jnz .lsp_done

    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_shut]; call str_contains
    test rax, rax; jz .lsp_try_init
    lea rdi, [LSP_MSG]; call lsp_extract_id
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_null_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_init:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_init]; call str_contains
    test rax, rax; jz .lsp_try_hover
    lea rdi, [LSP_MSG]; call lsp_extract_id
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_hover:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_hover]; call str_contains
    test rax, rax; jz .lsp_try_def
    lea rdi, [LSP_MSG]; call lsp_extract_id
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_hover_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_def:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_def]; call str_contains
    test rax, rax; jz .lsp_try_ren
    lea rdi, [LSP_MSG]; call lsp_extract_id
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_line]; call lsp_extract_int_key; mov r12, rax
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_char]; call lsp_extract_int_key; mov r13, rax
    lea r14, [LSP_URI]
    xor rbx, rbx
    # Try workspace-wide symbol lookup if line/char provided!
    test r12, r12; js .ld_fb
    test r13, r13; js .ld_fb
    mov rdi, r12; mov rsi, r13; call lsp_ident_at
    test rax, rax; jz .ld_fb
    xor r15, r15
.ld_ws:
    cmp r15, qword ptr [LSP_WS_CNT]; jge .ld_fb
    imul rax, r15, 576; lea rdi, [LSP_WS + rax]; lea rsi, [LSP_OLDNAME]
    call str_eq
    test rax, rax; jz .ld_wn
    imul rax, r15, 576; lea r14, [LSP_WS + rax + 48]
    mov rbx, qword ptr [LSP_WS + rax + 32]
    jmp .ld_send
.ld_wn:
    inc r15; jmp .ld_ws
.ld_fb:
    cmp qword ptr [FN_COUNT], 0; je .ld_send
    mov rbx, qword ptr [FN_TBL + 32]; test rbx, rbx; jz .ld_send; dec rbx
.ld_send:
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p1]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, r14; call buf_append_json_escaped
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p2]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, rbx; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p3]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, rbx; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p4]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_ren:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_ren]; call str_contains
    test rax, rax; jz .lsp_try_comp
    lea rdi, [LSP_MSG]; call lsp_extract_id
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_newname]; lea rdx, [LSP_NEWNAME]; mov rcx, 120; call lsp_extract_json_str
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_line]; call lsp_extract_int_key; mov r12, rax
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_char]; call lsp_extract_int_key; mov r13, rax
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_ren_p1]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_URI]; call buf_append_json_escaped
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_ren_p2]; call buf_append_cstr
    mov rdi, r12; mov rsi, r13; call lsp_ident_at
    test rax, rax; jz .lr_end
    mov r14, rax                   # old token length
    # Scan all tokens in TOK_BUF matching LSP_OLDNAME (already lexed by lsp_ident_at!)
    xor rbx, rbx                   # tok idx
    xor r15, r15                   # emit count
.lr_l:
    cmp rbx, qword ptr [TOK_COUNT]; jge .lr_end
    mov rax, rbx; shl rax, 5; lea rcx, [TOK_BUF + rax]
    cmp qword ptr [rcx + 0], 1; jne .lr_n
    push rcx
    mov rdi, rcx; lea rsi, [LSP_TOK_TMP]; call copy_tok_str
    lea rdi, [LSP_TOK_TMP]; lea rsi, [LSP_OLDNAME]; call str_eq
    pop rcx
    test rax, rax; jz .lr_n
    push rcx
    test r15, r15; jz .lr_nc
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_comma]; call buf_append_cstr
.lr_nc:
    pop rcx
    mov rax, qword ptr [rcx + 24]
    mov r8d, eax; test r8, r8; jz .lr_l0; dec r8
.lr_l0:
    shr rax, 32; mov r9, rax; test r9, r9; jz .lr_c0; dec r9
.lr_c0:
    push r9; push r8
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_1]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, qword ptr [rsp + 0]; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_2]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, qword ptr [rsp + 8]; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_3]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, qword ptr [rsp + 0]; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_2]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, qword ptr [rsp + 8]; add rdx, r14; call buf_append_i64
    pop r8; pop r9
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_4]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_NEWNAME]; call buf_append_json_escaped
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_re_5]; call buf_append_cstr
    inc r15
.lr_n:
    inc rbx; jmp .lr_l
.lr_end:
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_ren_p3]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_comp:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_comp]; call str_contains
    test rax, rax; jz .lsp_try_doc
    lea rdi, [LSP_MSG]; call lsp_extract_id
    mov qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_comp_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp .lsp_loop

.lsp_try_doc:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_open]; call str_contains
    test rax, rax; jnz .lsp_do_doc
    lea rdi, [LSP_MSG]; lea rsi, [lsp_m_chg]; call str_contains
    test rax, rax; jz .lsp_loop
.lsp_do_doc:
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_uri]; lea rdx, [LSP_URI]; mov rcx, 500; call lsp_extract_json_str
    lea rdi, [LSP_MSG]; lea rsi, [lsp_k_text]; lea rdx, [LSP_DOC]; mov rcx, 262100; call lsp_extract_json_str
    mov rdi, rax
    call lsp_publish_diags
    jmp .lsp_loop

.lsp_done:
    pop r15; pop r14; pop r13; pop r12; pop rbx
    ret
