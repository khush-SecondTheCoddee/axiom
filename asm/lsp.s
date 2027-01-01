.intel_syntax noprefix

# ------------------------------------------------------------------
# Axiom v3.1.0 — Pure x86-64 Stdio Language Server Protocol (`axiom lsp`)
# Zero Rust. Zero C. Zero Node. Zero libc. Zero external runtime.
#
# Speaks JSON-RPC 2.0 over stdin/stdout with `Content-Length: N\r\n\r\n`:
#   - initialize              -> capabilities + serverInfo
#   - textDocument/didOpen    -> run_all_checks -> publishDiagnostics
#   - textDocument/didChange  -> run_all_checks -> publishDiagnostics
#   - textDocument/hover      -> Axiom compiler hover info
#   - shutdown                -> result: null
#   - exit                    -> clean exit 0
# ------------------------------------------------------------------

.section .bss
.align 8
LSP_HDR:        .skip 512
LSP_MSG:        .skip 262144       # incoming JSON-RPC body
LSP_DOC:        .skip 262144       # extracted & unescaped .ax document text
LSP_URI:        .skip 512
LSP_ID:         .skip 64
LSP_RESP:       .skip 262144
LSP_RESP_LEN:   .skip 8
LSP_FRAME:      .skip 128
LSP_FRAME_LEN:  .skip 8
LSP_BYTE:       .skip 16

.section .rodata
lsp_cl:         .asciz "Content-Length:"
lsp_m_init:     .asciz "\"initialize\""
lsp_m_open:     .asciz "\"textDocument/didOpen\""
lsp_m_chg:      .asciz "\"textDocument/didChange\""
lsp_m_hover:    .asciz "\"textDocument/hover\""
lsp_m_def:      .asciz "\"textDocument/definition\""
lsp_m_comp:     .asciz "\"textDocument/completion\""
lsp_m_shut:     .asciz "\"shutdown\""
lsp_m_exit:     .asciz "\"exit\""
lsp_k_id:       .asciz "\"id\":"
lsp_k_uri:      .asciz "\"uri\":"
lsp_k_text:     .asciz "\"text\":"

lsp_hdr_pfx:    .asciz "Content-Length: "
lsp_hdr_end:    .asciz "\r\n\r\n"

lsp_r_init:     .asciz "{\"jsonrpc\":\"2.0\",\"id\":"
lsp_r_init_b:   .asciz ",\"result\":{\"capabilities\":{\"textDocumentSync\":1,\"hoverProvider\":true,\"definitionProvider\":true,\"completionProvider\":{}},\"serverInfo\":{\"name\":\"axiom-lsp\",\"version\":\"4.0.0\"}}}"
lsp_r_null_b:   .asciz ",\"result\":null}"
lsp_r_hover_b:  .asciz ",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"**Axiom v4.0.0** — 120 static, security, taint, secret, effect, and ownership checks (`AX001`–`AX120`).\"}}}"
lsp_r_def_p1:   .asciz ",\"result\":{\"uri\":\""
lsp_r_def_p2:   .asciz "\",\"range\":{\"start\":{\"line\":"
lsp_r_def_p3:   .asciz ",\"character\":0},\"end\":{\"line\":"
lsp_r_def_p4:   .asciz ",\"character\":1}}}}"
lsp_r_comp_b:   .asciz ",\"result\":{\"isIncomplete\":false,\"items\":[{\"label\":\"fn\",\"kind\":14},{\"label\":\"struct\",\"kind\":22},{\"label\":\"enum\",\"kind\":13},{\"label\":\"trait\",\"kind\":8},{\"label\":\"match\",\"kind\":14},{\"label\":\"let\",\"kind\":14},{\"label\":\"const\",\"kind\":14},{\"label\":\"eff\",\"kind\":14},{\"label\":\"cap\",\"kind\":14},{\"label\":\"escape_html\",\"kind\":3},{\"label\":\"sanitize_sql\",\"kind\":3},{\"label\":\"sanitize_cmd\",\"kind\":3},{\"label\":\"sanitize_path\",\"kind\":3},{\"label\":\"const_time_eq\",\"kind\":3},{\"label\":\"Result\",\"kind\":7},{\"label\":\"Option\",\"kind\":7},{\"label\":\"Vec\",\"kind\":7},{\"label\":\"Map\",\"kind\":7}]}}"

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

# lsp_read_byte() -> eax = byte (0..255) or -1 on EOF
lsp_read_byte:
    xor  rax, rax                  # sys_read
    xor  rdi, rdi                  # stdin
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

# lsp_read_exact(rdi = buf, rsi = n) -> rax = bytes read
lsp_read_exact:
    push rbx
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    xor  rbx, rbx
.lre_l:
    cmp  rbx, r13
    jge  .lre_d
    xor  rax, rax
    xor  rdi, rdi
    lea  rsi, [r12 + rbx]
    mov  rdx, r13
    sub  rdx, rbx
    syscall
    test rax, rax
    jle  .lre_d
    add  rbx, rax
    jmp  .lre_l
.lre_d:
    mov  rax, rbx
    pop  r13
    pop  r12
    pop  rbx
    ret

# lsp_send_json(rdi = body_ptr, rsi = body_len)
lsp_send_json:
    push r12
    push r13
    mov  r12, rdi
    mov  r13, rsi
    mov  qword ptr [LSP_FRAME_LEN], 0
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; lea rdx, [lsp_hdr_pfx]; call buf_append_cstr
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; mov rdx, r13; call buf_append_i64
    lea  rdi, [LSP_FRAME]; lea rsi, [LSP_FRAME_LEN]; lea rdx, [lsp_hdr_end]; call buf_append_cstr
    # Write header
    mov  rax, 1; mov rdi, 1; lea rsi, [LSP_FRAME]; mov rdx, qword ptr [LSP_FRAME_LEN]; syscall
    # Write body
    mov  rax, 1; mov rdi, 1; mov rsi, r12; mov rdx, r13; syscall
    pop  r13
    pop  r12
    ret

# lsp_read_frame() -> rax = body_len (>0) or -1 on EOF
lsp_read_frame:
    push rbx
    push r12
    xor  r12, r12                  # content_length
    xor  rbx, rbx                  # hdr_len
.lrf_line:
    call lsp_read_byte
    test eax, eax
    js   .lrf_eof
    cmp  rbx, 500
    jge  .lrf_eof
    mov  byte ptr [LSP_HDR + rbx], al
    inc  rbx
    cmp  al, 10
    jne  .lrf_line
    mov  byte ptr [LSP_HDR + rbx], 0
    # Empty line (\r\n or \n) ends headers
    cmp  rbx, 2
    jg   .lrf_parse
    cmp  r12, 0
    jg   .lrf_body
    xor  rbx, rbx
    jmp  .lrf_line
.lrf_parse:
    lea  rdi, [LSP_HDR]
    lea  rsi, [lsp_cl]
    call str_ci_contains_n_hdr
    test rax, rax
    jz   .lrf_rst
    mov  rdi, rax
    call lsp_parse_uint
    mov  r12, rax
.lrf_rst:
    xor  rbx, rbx
    jmp  .lrf_line
.lrf_body:
    cmp  r12, 262100
    jge  .lrf_eof
    lea  rdi, [LSP_MSG]
    mov  rsi, r12
    call lsp_read_exact
    cmp  rax, r12
    jne  .lrf_eof
    mov  byte ptr [LSP_MSG + r12], 0
    mov  rax, r12
    pop  r12
    pop  rbx
    ret
.lrf_eof:
    mov  rax, -1
    pop  r12
    pop  rbx
    ret

# Find "Content-Length:" at start of header line -> rax = ptr past ':' or 0
str_ci_contains_n_hdr:
    xor  rcx, rcx
.sch_l:
    mov  al, byte ptr [rsi + rcx]
    test al, al
    jz   .sch_hit
    mov  dl, byte ptr [rdi + rcx]
    cmp  al, 'A'; jl .sch_a; cmp al, 'Z'; jg .sch_a; add al, 32
.sch_a:
    cmp  dl, 'A'; jl .sch_b; cmp dl, 'Z'; jg .sch_b; add dl, 32
.sch_b:
    cmp  al, dl
    jne  .sch_no
    inc  rcx
    jmp  .sch_l
.sch_hit:
    lea  rax, [rdi + rcx]
    ret
.sch_no:
    xor  rax, rax
    ret

lsp_parse_uint:
    xor  rax, rax
.lpu_ws:
    mov  cl, byte ptr [rdi]
    cmp  cl, ' '; je .lpu_n
    cmp  cl, 9;   je .lpu_n
    jmp  .lpu_d
.lpu_n:
    inc  rdi
    jmp  .lpu_ws
.lpu_d:
    movzx ecx, byte ptr [rdi]
    sub  ecx, '0'
    cmp  ecx, 9
    ja   .lpu_done
    imul rax, rax, 10
    add  rax, rcx
    inc  rdi
    jmp  .lpu_d
.lpu_done:
    ret

# lsp_extract_id(rdi = msg) -> fills LSP_ID (defaults to "0")
lsp_extract_id:
    lea  rsi, [lsp_k_id]
    call str_contains
    test rax, rax
    jz   .lei_def
    add  rax, 5
.lei_ws:
    cmp  byte ptr [rax], ' '
    jne  .lei_cp_init
    inc  rax
    jmp  .lei_ws
.lei_cp_init:
    xor  rcx, rcx
.lei_cp:
    mov  dl, byte ptr [rax + rcx]
    cmp  dl, ','
    je   .lei_end
    cmp  dl, '}'
    je   .lei_end
    cmp  dl, ' '
    je   .lei_end
    test dl, dl
    jz   .lei_end
    cmp  rcx, 60
    jge  .lei_end
    mov  byte ptr [LSP_ID + rcx], dl
    inc  rcx
    jmp  .lei_cp
.lei_end:
    mov  byte ptr [LSP_ID + rcx], 0
    ret
.lei_def:
    mov  byte ptr [LSP_ID], '0'
    mov  byte ptr [LSP_ID + 1], 0
    ret

# lsp_extract_json_str(rdi = hay, rsi = key_cstr, rdx = dst, rcx = max_len) -> rax = out_len (unescapes \n \t \" \\)
lsp_extract_json_str:
    push rbx
    push r12
    push r13
    push r14
    mov  r12, rdx                  # dst
    mov  r13, rcx                  # max_len
    mov  r14, rsi                  # key
    call str_contains
    test rax, rax
    jz   .lejs_empty
    mov  rbx, rax
    # Advance past key length
    xor  rcx, rcx
.lejs_kl:
    cmp  byte ptr [r14 + rcx], 0
    je   .lejs_ka
    inc  rcx
    jmp  .lejs_kl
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
    inc  rbx
    jmp  .lejs_ws
.lejs_oq:
    cmp  al, '"'
    jne  .lejs_empty
    inc  rbx
    xor  rcx, rcx                  # out len
.lejs_l:
    lea  rax, [rcx + 2]
    cmp  rax, r13
    jge  .lejs_end
    mov  al, byte ptr [rbx]
    test al, al
    jz   .lejs_end
    cmp  al, '"'
    je   .lejs_end
    cmp  al, 92                    # '\\'
    jne  .lejs_st
    inc  rbx
    mov  al, byte ptr [rbx]
    test al, al
    jz   .lejs_end
    cmp  al, 'n'; jne .lejs_t; mov al, 10; jmp .lejs_st
.lejs_t:
    cmp  al, 'r'; jne .lejs_t2; mov al, 13; jmp .lejs_st
.lejs_t2:
    cmp  al, 't'; jne .lejs_st; mov al, 9
.lejs_st:
    mov  byte ptr [r12 + rcx], al
    inc  rcx
    inc  rbx
    jmp  .lejs_l
.lejs_end:
    mov  byte ptr [r12 + rcx], 0
    mov  rax, rcx
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret
.lejs_empty:
    mov  byte ptr [r12], 0
    xor  rax, rax
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# lsp_publish_diags(rdi = doc_len)
lsp_publish_diags:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov  rsi, rdi
    lea  rdi, [LSP_DOC]
    call run_all_checks

    mov  qword ptr [LSP_RESP_LEN], 0
    lea  r14, [LSP_RESP]
    lea  r15, [LSP_RESP_LEN]
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub1]; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; lea rdx, [LSP_URI];    call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub2]; call buf_append_cstr

    xor  rbx, rbx
.lpd_l:
    cmp  rbx, qword ptr [DIAG_COUNT]
    jge  .lpd_end
    test rbx, rbx
    jz   .lpd_nc
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_comma]; call buf_append_cstr
.lpd_nc:
    mov  rax, rbx
    shl  rax, 5
    lea  rcx, [DIAG_BUF + rax]
    mov  r8, qword ptr [rcx + 0]   # rule_idx (0..119)
    mov  r9, qword ptr [rcx + 8]   # 1-based line
    mov  r10, qword ptr [rcx + 16] # 1-based col
    # Convert to 0-based LSP line/char
    test r9, r9
    jz   .lpd_l0
    dec  r9
.lpd_l0:
    test r10, r10
    jz   .lpd_c0
    dec  r10
.lpd_c0:
    imul rax, r8, 56
    lea  r12, [CHECKS_TABLE + rax]
    push r10
    push r9
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d1]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 0]
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d2]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 8]
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d3]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 0]
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d2]; call buf_append_cstr
    mov rdx, qword ptr [rsp + 8]
    inc rdx
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    pop  r9
    pop  r10
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d4]; call buf_append_cstr
    # Severity: 1=Error, 2=Warning, 3=Info
    mov  rcx, qword ptr [r12 + 16]
    mov  rdx, 3
    cmp  byte ptr [rcx], 'e'
    jne  .lpd_sw
    mov  rdx, 1
    jmp  .lpd_sp
.lpd_sw:
    cmp  byte ptr [rcx], 'w'
    jne  .lpd_sp
    mov  rdx, 2
.lpd_sp:
    mov rdi, r14; mov rsi, r15; call buf_append_i64
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d5]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 0]
    mov rdi, r14; mov rsi, r15; call buf_append_cstr
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d6]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 24]
    mov rdi, r14; mov rsi, r15; call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_dash_sp]; call buf_append_cstr
    mov rdx, qword ptr [r12 + 40]
    mov rdi, r14; mov rsi, r15; call buf_append_json_escaped
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_d7]; call buf_append_cstr
    inc  rbx
    jmp  .lpd_l
.lpd_end:
    mov rdi, r14; mov rsi, r15; lea rdx, [lsp_n_pub3]; call buf_append_cstr
    lea  rdi, [LSP_RESP]
    mov  rsi, qword ptr [LSP_RESP_LEN]
    call lsp_send_json
    pop  r15
    pop  r14
    pop  r13
    pop  r12
    pop  rbx
    ret

# run_lsp_server() -> loops until EOF or `exit` notification
.global run_lsp_server
run_lsp_server:
    push rbx
    push r12
.lsp_loop:
    call lsp_read_frame
    test rax, rax
    js   .lsp_done

    # Check exit
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_exit]; call str_contains
    test rax, rax
    jnz  .lsp_done

    # Check shutdown
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_shut]; call str_contains
    test rax, rax
    jz   .lsp_try_init
    lea  rdi, [LSP_MSG]; call lsp_extract_id
    mov  qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_null_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp  .lsp_loop

.lsp_try_init:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_init]; call str_contains
    test rax, rax
    jz   .lsp_try_hover
    lea  rdi, [LSP_MSG]; call lsp_extract_id
    mov  qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp  .lsp_loop

.lsp_try_hover:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_hover]; call str_contains
    test rax, rax
    jz   .lsp_try_def
    lea  rdi, [LSP_MSG]; call lsp_extract_id
    mov  qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_hover_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp  .lsp_loop

.lsp_try_def:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_def]; call str_contains
    test rax, rax
    jz   .lsp_try_comp
    lea  rdi, [LSP_MSG]; call lsp_extract_id
    mov  qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    # Jump to first function definition in FN_TBL (0-based line) if available
    xor  rbx, rbx
    cmp  qword ptr [FN_COUNT], 0
    je   .lsp_def_go
    mov  rbx, qword ptr [FN_TBL + 32]
    test rbx, rbx
    jz   .lsp_def_go
    dec  rbx
.lsp_def_go:
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p1]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_URI]; call buf_append_json_escaped
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p2]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, rbx; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p3]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; mov rdx, rbx; call buf_append_i64
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_def_p4]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp  .lsp_loop

.lsp_try_comp:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_comp]; call str_contains
    test rax, rax
    jz   .lsp_try_doc
    lea  rdi, [LSP_MSG]; call lsp_extract_id
    mov  qword ptr [LSP_RESP_LEN], 0
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_init]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [LSP_ID]; call buf_append_cstr
    lea rdi, [LSP_RESP]; lea rsi, [LSP_RESP_LEN]; lea rdx, [lsp_r_comp_b]; call buf_append_cstr
    lea rdi, [LSP_RESP]; mov rsi, qword ptr [LSP_RESP_LEN]; call lsp_send_json
    jmp  .lsp_loop

.lsp_try_doc:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_open]; call str_contains
    test rax, rax
    jnz  .lsp_do_doc
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_m_chg]; call str_contains
    test rax, rax
    jz   .lsp_loop
.lsp_do_doc:
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_k_uri]; lea rdx, [LSP_URI]; mov rcx, 500; call lsp_extract_json_str
    lea  rdi, [LSP_MSG]; lea rsi, [lsp_k_text]; lea rdx, [LSP_DOC]; mov rcx, 262100; call lsp_extract_json_str
    mov  rdi, rax
    call lsp_publish_diags
    jmp  .lsp_loop

.lsp_done:
    pop  r12
    pop  rbx
    ret
