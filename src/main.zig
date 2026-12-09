//! CLI do ARA 327.
//!
//! Uso:
//!   ara327                  (sem argumentos = demo)
//!   ara327 --version
//!   ara327 demo
//!   ara327 minimizar <funcao> <metodo> [--x0 0,0] [--tol 1e-8] [--maxiter 1000]
//!   ara327 lp
//!   ara327 serve [--port 3270]

const std = @import("std");
const funcoes = @import("funcoes.zig");
const metodos = @import("metodos.zig");
const lp = @import("lp.zig");
const web = @import("web.zig");

const versao = "ARA 327 1.0.0";

const ajuda: []const u8 =
    \\ARA 327 — Otimização Numérica ("Toda função tem um vale.")
    \\
    \\Uso:
    \\  ara327                              mostra o demo
    \\  ara327 --version                    mostra a versão
    \\  ara327 demo                         roda o demo completo
    \\  ara327 minimizar <funcao> <metodo> [--x0 0,0] [--tol 1e-8] [--maxiter 1000]
    \\  ara327 lp                          simplex no exemplo (max 3x+2y)
    \\  ara327 serve [--port 3270]         servidor web local
    \\
    \\Funções: esfera, rosenbrock, beale, himmelblau, booth, rastrigin, ackley
    \\Métodos: gradiente, newton, nelder-mead, secao-aurea
    \\  (para secao-aurea, --x0 "a,b" é o intervalo de busca, ex. --x0 -2,2)
    \\
;

fn erroFatal(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("erro: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

/// Converte "a,b,c" em coordenadas (o chamador é dono do slice).
pub fn parseX0(texto: []const u8, alloc: std.mem.Allocator) ![]f64 {
    var lista: std.ArrayList(f64) = .empty;
    errdefer lista.deinit(alloc);
    var it = std.mem.splitScalar(u8, texto, ',');
    while (it.next()) |parte| {
        const v = std.fmt.parseFloat(f64, std.mem.trim(u8, parte, " ")) catch
            return error.PontoInvalido;
        try lista.append(alloc, v);
    }
    if (lista.items.len == 0) return error.PontoInvalido;
    return lista.toOwnedSlice(alloc);
}

/// Opções do comando `minimizar`.
pub const OpcoesMinimizar = struct {
    funcao: funcoes.Funcao,
    metodo: metodos.Metodo,
    x0: []f64,
    tol: f64,
    maxiter: usize,
    /// Para seção áurea: intervalo [a, b] (extraído de --x0).
    intervalo: ?[2]f64 = null,

    pub fn deinit(self: *OpcoesMinimizar, alloc: std.mem.Allocator) void {
        alloc.free(self.x0);
    }
};

/// Interpreta os argumentos de `minimizar` (sem o nome do comando).
pub fn parseMinimizar(args: []const []const u8, alloc: std.mem.Allocator) !OpcoesMinimizar {
    if (args.len < 2) return error.ArgumentosInsuficientes;
    const f = funcoes.Funcao.deNome(args[0]) orelse return error.FuncaoInvalida;
    const m = metodos.Metodo.deNome(args[1]) orelse return error.MetodoInvalido;

    var x0: []f64 = try f.pontoInicialPadrao(alloc);
    errdefer alloc.free(x0);
    var tol: f64 = 1e-8;
    var maxiter: usize = 1000;
    var intervalo: ?[2]f64 = null;

    var i: usize = 2;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--x0")) {
            if (i + 1 >= args.len) return error.OpcaoSemValor;
            i += 1;
            const valores = parseX0(args[i], alloc) catch return error.PontoInvalido;
            if (m == .secao_aurea) {
                if (valores.len != 2) {
                    alloc.free(valores);
                    return error.PontoInvalido;
                }
                intervalo = .{ valores[0], valores[1] };
                alloc.free(valores);
            } else {
                alloc.free(x0);
                x0 = valores;
            }
        } else if (std.mem.eql(u8, arg, "--tol")) {
            if (i + 1 >= args.len) return error.OpcaoSemValor;
            i += 1;
            tol = std.fmt.parseFloat(f64, args[i]) catch return error.ToleranciaInvalida;
            if (!(tol > 0)) return error.ToleranciaInvalida;
        } else if (std.mem.eql(u8, arg, "--maxiter")) {
            if (i + 1 >= args.len) return error.OpcaoSemValor;
            i += 1;
            maxiter = std.fmt.parseInt(usize, args[i], 10) catch return error.MaxiterInvalido;
            if (maxiter == 0) return error.MaxiterInvalido;
        } else {
            return error.OpcaoDesconhecida;
        }
    }

    if (f != .esfera and m != .secao_aurea and x0.len != 2) return error.PontoInvalido;
    if (f == .esfera and x0.len == 0) return error.PontoInvalido;

    return .{
        .funcao = f,
        .metodo = m,
        .x0 = x0,
        .tol = tol,
        .maxiter = maxiter,
        .intervalo = intervalo,
    };
}

/// Imprime um ponto como "(a, b, ...)".
fn imprimirPonto(out: *std.Io.Writer, ponto: []const f64) !void {
    try out.writeAll("(");
    for (ponto, 0..) |xi, i| {
        if (i > 0) try out.writeAll(", ");
        // Normaliza -0 e valores abaixo da precisão impressa para 0.
        try out.print("{d:.6}", .{if (@abs(xi) < 0.0000005) @as(f64, 0) else xi});
    }
    try out.writeAll(")");
}

fn imprimirResultado(out: *std.Io.Writer, titulo: []const u8, r: *const metodos.Resultado) !void {
    try out.print("{s}\n", .{titulo});
    try out.writeAll("  ponto: ");
    try imprimirPonto(out, r.ponto);
    try out.print("\n  valor: {d:.10}\n  iterações: {d}\n  convergiu: {s}\n", .{
        r.valor,
        r.iteracoes,
        if (r.convergiu) "sim" else "não",
    });
}

pub fn demo(out: *std.Io.Writer, alloc: std.mem.Allocator) !void {
    try out.print("ARA 327 — Otimização Numérica\n\"Toda função tem um vale.\"\n\n", .{});

    var r1 = try metodos.nelderMead(.rosenbrock, &[_]f64{ 0, 0 }, 1e-8, 1000, alloc);
    defer r1.deinit(alloc);
    try imprimirResultado(out, "1) Rosenbrock + Nelder-Mead, de (0, 0):", &r1);

    var r2 = try metodos.gradienteDescendente(.esfera, &[_]f64{ 1, 2 }, 1e-8, 1000, alloc);
    defer r2.deinit(alloc);
    try imprimirResultado(out, "\n2) Esfera + gradiente descendente, de (1, 2):", &r2);

    var r3 = try metodos.newton(.esfera, &[_]f64{ 3, -2 }, 1e-8, 100, alloc);
    defer r3.deinit(alloc);
    try imprimirResultado(out, "\n3) Esfera + Newton, de (3, -2) (quadrática: 1 passo):", &r3);

    var r4 = try metodos.secaoAurea(.esfera, &[_]f64{0}, -2, 2, 1e-10, 100, alloc);
    defer r4.deinit(alloc);
    try imprimirResultado(out, "\n4) Esfera + seção áurea em [-2, 2]:", &r4);

    var r5 = try metodos.nelderMead(.beale, &[_]f64{ 0, 0 }, 1e-8, 1000, alloc);
    defer r5.deinit(alloc);
    try imprimirResultado(out, "\n5) Beale + Nelder-Mead, de (0, 0):", &r5);

    var r6 = try metodos.nelderMead(.himmelblau, &[_]f64{ 0, 0 }, 1e-8, 1000, alloc);
    defer r6.deinit(alloc);
    try imprimirResultado(out, "\n6) Himmelblau + Nelder-Mead, de (0, 0):", &r6);

    var r7 = try metodos.gradienteDescendente(.rastrigin, &[_]f64{ 0.5, 0.5 }, 1e-8, 2000, alloc);
    defer r7.deinit(alloc);
    try imprimirResultado(out, "\n7) Rastrigin + gradiente descendente, de (0.5, 0.5):", &r7);

    var r8 = try metodos.nelderMead(.ackley, &[_]f64{ 0.5, 0.5 }, 1e-8, 1000, alloc);
    defer r8.deinit(alloc);
    try imprimirResultado(out, "\n8) Ackley + Nelder-Mead, de (0.5, 0.5):", &r8);

    var r9 = try metodos.nelderMead(.booth, &[_]f64{ 0, 0 }, 1e-8, 1000, alloc);
    defer r9.deinit(alloc);
    try imprimirResultado(out, "\n9) Booth + Nelder-Mead, de (0, 0):", &r9);

    var l = try lp.resolverExemplo(alloc);
    defer l.deinit(alloc);
    try out.print("\n10) Programação linear (simplex):\n  max 3x + 2y, s.a. x + y ≤ 4, x + 2y ≤ 6, x, y ≥ 0\n  ponto: ", .{});
    try imprimirPonto(out, l.ponto);
    try out.print("\n  valor: {d:.10}\n  status: {s}\n", .{ l.valor, @tagName(l.status) });
}

fn comandoMinimizar(args: []const []const u8, out: *std.Io.Writer, alloc: std.mem.Allocator) !void {
    var op = parseMinimizar(args, alloc) catch |e| switch (e) {
        error.ArgumentosInsuficientes => erroFatal("uso: minimizar <funcao> <metodo> [--x0 0,0] [--tol 1e-8] [--maxiter 1000]", .{}),
        error.FuncaoInvalida => erroFatal("função inválida: use esfera, rosenbrock, beale, himmelblau, booth, rastrigin ou ackley", .{}),
        error.MetodoInvalido => erroFatal("método inválido: use gradiente, newton, nelder-mead ou secao-aurea", .{}),
        error.OpcaoSemValor => erroFatal("opção sem valor: informe o valor após a opção", .{}),
        error.OpcaoDesconhecida => erroFatal("opção desconhecida: use --x0, --tol ou --maxiter", .{}),
        error.PontoInvalido => erroFatal("ponto inválido: use coordenadas separadas por vírgula, ex. --x0 0,0 (para secao-aurea, --x0 a,b é o intervalo)", .{}),
        error.ToleranciaInvalida => erroFatal("tol inválida: use um número positivo, ex. 1e-8", .{}),
        error.MaxiterInvalido => erroFatal("maxiter inválido: use um inteiro positivo", .{}),
        error.OutOfMemory => return error.OutOfMemory,
    };
    defer op.deinit(alloc);

    var resultado: metodos.Resultado = undefined;
    if (op.metodo == .secao_aurea) {
        const intervalo = op.intervalo orelse [2]f64{ -5, 5 };
        resultado = try metodos.secaoAurea(op.funcao, op.x0, intervalo[0], intervalo[1], op.tol, op.maxiter, alloc);
    } else {
        resultado = try metodos.minimizar(op.funcao, op.metodo, op.x0, op.tol, op.maxiter, alloc);
    }
    defer resultado.deinit(alloc);

    const titulo = try std.fmt.allocPrint(alloc, "ARA 327 — minimizar {s} ({s})", .{ op.funcao.nome(), op.metodo.nome() });
    defer alloc.free(titulo);
    try imprimirResultado(out, titulo, &resultado);
}

fn comandoLp(out: *std.Io.Writer, alloc: std.mem.Allocator) !void {
    var r = try lp.resolverExemplo(alloc);
    defer r.deinit(alloc);
    try out.print("ARA 327 — programação linear (simplex)\n  max 3x + 2y, s.a. x + y ≤ 4, x + 2y ≤ 6, x, y ≥ 0\n  ponto: ", .{});
    try imprimirPonto(out, r.ponto);
    try out.print("\n  valor: {d:.10}\n  status: {s}\n", .{ r.valor, @tagName(r.status) });
}

pub fn main(init: std.process.Init) !void {
    const arena: std.mem.Allocator = init.arena.allocator();
    const io = init.io;

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_file_writer: std.Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const out = &stdout_file_writer.interface;

    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        try demo(out, arena);
        try out.flush();
        return;
    }
    const cmd = args[1];
    if (std.mem.eql(u8, cmd, "--version")) {
        try out.print("{s}\n", .{versao});
    } else if (std.mem.eql(u8, cmd, "--help") or std.mem.eql(u8, cmd, "-h") or std.mem.eql(u8, cmd, "ajuda")) {
        try out.print("{s}", .{ajuda});
    } else if (std.mem.eql(u8, cmd, "demo")) {
        try demo(out, arena);
    } else if (std.mem.eql(u8, cmd, "minimizar")) {
        const resto = try arena.alloc([]const u8, args.len - 2);
        for (args[2..], 0..) |a, i| resto[i] = a;
        try comandoMinimizar(resto, out, arena);
    } else if (std.mem.eql(u8, cmd, "lp")) {
        try comandoLp(out, arena);
    } else if (std.mem.eql(u8, cmd, "serve")) {
        var porta: u16 = 3270;
        var i: usize = 2;
        while (i < args.len) : (i += 1) {
            if (std.mem.eql(u8, args[i], "--port")) {
                if (i + 1 >= args.len) erroFatal("--port precisa de um valor, ex. --port 3270", .{});
                i += 1;
                porta = std.fmt.parseInt(u16, args[i], 10) catch
                    erroFatal("porta inválida: use um número entre 1 e 65535", .{});
            } else {
                erroFatal("opção desconhecida para serve: {s} (use --port)", .{args[i]});
            }
        }
        try out.flush();
        web.servir(io, porta, arena) catch |e| {
            erroFatal("não foi possível subir o servidor na porta {d}: {s}", .{ porta, @errorName(e) });
        };
    } else {
        erroFatal("comando desconhecido: {s}\nUse --help para ver os comandos.", .{cmd});
    }
    try out.flush();
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;

test "parseX0 aceita coordenadas" {
    const x = try parseX0("0,0", std.testing.allocator);
    defer std.testing.allocator.free(x);
    try expect(x.len == 2);
    try expect(x[0] == 0 and x[1] == 0);
    const y = try parseX0("-1.5, 2.25", std.testing.allocator);
    defer std.testing.allocator.free(y);
    try expect(y[0] == -1.5 and y[1] == 2.25);
}

test "parseX0 rejeita texto inválido" {
    try expect(parseX0("abc", std.testing.allocator) == error.PontoInvalido);
    try expect(parseX0("", std.testing.allocator) == error.PontoInvalido);
}

test "parseMinimizar com opções" {
    const args = [_][]const u8{ "rosenbrock", "nelder-mead", "--x0", "0,0", "--tol", "1e-6", "--maxiter", "500" };
    var op = try parseMinimizar(&args, std.testing.allocator);
    defer op.deinit(std.testing.allocator);
    try expect(op.funcao == .rosenbrock);
    try expect(op.metodo == .nelder_mead);
    try expect(op.x0.len == 2);
    try expect(op.tol == 1e-6);
    try expect(op.maxiter == 500);
}

test "parseMinimizar rejeita função e método inválidos" {
    const args_f = [_][]const u8{ "banana", "nelder-mead" };
    try expect(parseMinimizar(&args_f, std.testing.allocator) == error.FuncaoInvalida);
    const args_m = [_][]const u8{ "esfera", "banana" };
    try expect(parseMinimizar(&args_m, std.testing.allocator) == error.MetodoInvalido);
    const args_poucos = [_][]const u8{"esfera"};
    try expect(parseMinimizar(&args_poucos, std.testing.allocator) == error.ArgumentosInsuficientes);
}

test "parseMinimizar rejeita opção desconhecida e tol inválida" {
    const args_o = [_][]const u8{ "esfera", "gradiente", "--banana", "1" };
    try expect(parseMinimizar(&args_o, std.testing.allocator) == error.OpcaoDesconhecida);
    const args_t = [_][]const u8{ "esfera", "gradiente", "--tol", "-1" };
    try expect(parseMinimizar(&args_t, std.testing.allocator) == error.ToleranciaInvalida);
    const args_m = [_][]const u8{ "esfera", "gradiente", "--maxiter", "0" };
    try expect(parseMinimizar(&args_m, std.testing.allocator) == error.MaxiterInvalido);
}

test "parseMinimizar de seção áurea usa --x0 como intervalo" {
    const args = [_][]const u8{ "esfera", "secao-aurea", "--x0", "-2,2" };
    var op = try parseMinimizar(&args, std.testing.allocator);
    defer op.deinit(std.testing.allocator);
    try expect(op.intervalo != null);
    try expect(op.intervalo.?[0] == -2);
    try expect(op.intervalo.?[1] == 2);
}

test "versão exata" {
    try expect(std.mem.eql(u8, versao, "ARA 327 1.0.0"));
}
