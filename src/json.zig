//! Construção de JSON (manual, com std.fmt) para as respostas da API.

const std = @import("std");
const funcoes = @import("funcoes.zig");
const metodos = @import("metodos.zig");
const lp = @import("lp.zig");

/// Formata um f64 como número JSON (sempre finito).
fn num(v: f64) f64 {
    if (std.math.isNan(v) or std.math.isInf(v)) return 0;
    if (v == 0) return 0; // evita "-0"
    return v;
}

/// JSON de erro: {"erro": "mensagem"}.
pub fn erroJson(mensagem: []const u8, alloc: std.mem.Allocator) ![]u8 {
    return std.fmt.allocPrint(alloc, "{{\"erro\": \"{s}\"}}", .{mensagem});
}

/// JSON do resultado de uma minimização:
/// {"funcao","metodo","ponto":[...],"valor":...,"iteracoes":...,"convergiu":true,"historico":[...]}
pub fn resultadoJson(
    f: funcoes.Funcao,
    metodo: metodos.Metodo,
    r: *const metodos.Resultado,
    alloc: std.mem.Allocator,
) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.print(alloc, "{{\"funcao\": \"{s}\", \"metodo\": \"{s}\", \"ponto\": [", .{ f.nome(), metodo.nome() });
    for (r.ponto, 0..) |xi, i| {
        if (i > 0) try out.appendSlice(alloc, ", ");
        try out.print(alloc, "{d:.10}", .{num(xi)});
    }
    try out.print(alloc, "], \"valor\": {d:.10}, \"iteracoes\": {d}, \"convergiu\": {s}, \"historico\": [", .{
        num(r.valor),
        r.iteracoes,
        if (r.convergiu) "true" else "false",
    });
    for (r.historico, 0..) |v, i| {
        if (i > 0) try out.appendSlice(alloc, ", ");
        try out.print(alloc, "{d:.10}", .{num(v)});
    }
    try out.appendSlice(alloc, "]}");
    return out.toOwnedSlice(alloc);
}

/// JSON do resultado do simplex:
/// {"ponto":[...],"valor":...,"status":"otimo"}
pub fn lpJson(r: *const lp.LpResultado, alloc: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, "{\"ponto\": [");
    for (r.ponto, 0..) |xi, i| {
        if (i > 0) try out.appendSlice(alloc, ", ");
        try out.print(alloc, "{d:.10}", .{num(xi)});
    }
    try out.print(alloc, "], \"valor\": {d:.10}, \"status\": \"{s}\"}}", .{
        num(r.valor),
        @tagName(r.status),
    });
    return out.toOwnedSlice(alloc);
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;

test "erro JSON" {
    const s = try erroJson("parâmetro ausente", std.testing.allocator);
    defer std.testing.allocator.free(s);
    try expect(std.mem.eql(u8, s, "{\"erro\": \"parâmetro ausente\"}"));
}

test "resultado JSON contém os campos" {
    var r = try metodos.nelderMead(.esfera, &[_]f64{ 1, 1 }, 1e-8, 100, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    const s = try resultadoJson(.esfera, .nelder_mead, &r, std.testing.allocator);
    defer std.testing.allocator.free(s);
    try expect(std.mem.indexOf(u8, s, "\"funcao\": \"esfera\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"metodo\": \"nelder-mead\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"ponto\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"valor\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"iteracoes\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"convergiu\"") != null);
    try expect(std.mem.indexOf(u8, s, "\"historico\"") != null);
    try expect(std.mem.indexOf(u8, s, "nan") == null);
    try expect(std.mem.indexOf(u8, s, "inf") == null);
}

test "LP JSON contém ótimo (4, 0) e 12" {
    var r = try lp.resolverExemplo(std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    const s = try lpJson(&r, std.testing.allocator);
    defer std.testing.allocator.free(s);
    try expect(std.mem.indexOf(u8, s, "\"status\": \"otimo\"") != null);
    try expect(std.mem.indexOf(u8, s, "12") != null);
}
