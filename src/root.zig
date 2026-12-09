//! ARA 327 — Otimização Numérica.
//!
//! Módulo biblioteca: reexporta as funções-benchmark, os métodos de
//! minimização, o simplex de programação linear, a geração de SVG e o
//! servidor web. A CLI vive em `main.zig`.

pub const funcoes = @import("funcoes.zig");
pub const metodos = @import("metodos.zig");
pub const lp = @import("lp.zig");
pub const svg = @import("svg.zig");
pub const json = @import("json.zig");
pub const web = @import("web.zig");

test {
    // Garante que os blocos `test` dos módulos sejam executados.
    _ = @import("funcoes.zig");
    _ = @import("metodos.zig");
    _ = @import("lp.zig");
    _ = @import("svg.zig");
    _ = @import("json.zig");
    _ = @import("web.zig");
}
