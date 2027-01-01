pub mod analyzer;
pub mod ast;
pub mod checks;
pub mod codegen;
pub mod diag;
pub mod elf64;
pub mod fixer;
pub mod human;
pub mod json;
pub mod lexer;
pub mod native;
pub mod parser;
pub mod span;
pub mod token;
pub mod x86_64;

use analyzer::Analyzer;
use ast::Program;
use diag::Diagnostic;
use lexer::Lexer;
use parser::Parser;

pub struct AnalysisResult {
    pub program: Program,
    pub diags: Vec<Diagnostic>,
}

/// Full Axiom frontend pipeline: Lex -> Parse -> 120-check semantic/security analysis.
pub fn analyze_source(src: &str, file: &str) -> AnalysisResult {
    let mut lexer = Lexer::new(src, file);
    let tokens = lexer.tokenize();
    let mut parser = Parser::new(tokens, file);
    let program = parser.parse_program();
    let mut analyzer = Analyzer::new(src, file);
    analyzer.analyze(&program);

    let mut diags = Vec::new();
    diags.extend(lexer.diags);
    diags.extend(parser.diags);
    diags.extend(analyzer.diags);

    // Sort deterministically by line, col, code (great for AI diffs & stability)
    diags.sort_by(|a, b| {
        a.span
            .line
            .cmp(&b.span.line)
            .then_with(|| a.span.col.cmp(&b.span.col))
            .then_with(|| a.code.cmp(b.code))
    });

    AnalysisResult { program, diags }
}
