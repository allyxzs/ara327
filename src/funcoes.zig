//! Funções-benchmark de otimização numérica.
//!
//! Todas têm mínimo conhecido e gradiente analítico (exceto Ackley, que usa
//! diferenças centrais por causa da singularidade em 0). O gradiente numérico
//! por diferenças centrais está disponível como fallback e para testes.

const std = @import("std");

/// Funções-benchmark disponíveis.
pub const Funcao = enum {
    esfera,
    rosenbrock,
    beale,
    himmelblau,
    booth,
    rastrigin,
    ackley,

    /// Nome em minúsculas usado na CLI e na API web.
    pub fn nome(f: Funcao) []const u8 {
        return switch (f) {
            .esfera => "esfera",
            .rosenbrock => "rosenbrock",
            .beale => "beale",
            .himmelblau => "himmelblau",
            .booth => "booth",
            .rastrigin => "rastrigin",
            .ackley => "ackley",
        };
    }

    /// Descrição curta em pt-BR.
    pub fn descricao(f: Funcao) []const u8 {
        return switch (f) {
            .esfera => "f(x) = Σx² — mínimo 0 em (0, …, 0)",
            .rosenbrock => "f(x,y) = (1−x)² + 100(y−x²)² — mínimo 0 em (1, 1)",
            .beale => "f(x,y) = (1.5−x+xy)² + (2.25−x+xy²)² + (2.625−x+xy³)² — mínimo 0 em (3, 0.5)",
            .himmelblau => "f(x,y) = (x²+y−11)² + (x+y²−7)² — mínimo 0 em 4 pontos",
            .booth => "f(x,y) = (x+2y−7)² + (2x+y−5)² — mínimo 0 em (1, 3)",
            .rastrigin => "f(x) = 10n + Σ(x² − 10cos(2πx)) — mínimo 0 em (0, …, 0), multimodal",
            .ackley => "f(x,y) = −20exp(−0.2√((x²+y²)/2)) − exp((cos 2πx + cos 2πy)/2) + 20 + e — mínimo 0 em (0, 0)",
        };
    }

    /// Converte um nome de CLI/API para a função, ou null se inválido.
    pub fn deNome(texto: []const u8) ?Funcao {
        inline for (@typeInfo(Funcao).@"enum".field_names, @typeInfo(Funcao).@"enum".field_values) |nome_campo, valor| {
            if (std.mem.eql(u8, texto, nome_campo)) return @enumFromInt(valor);
        }
        return null;
    }

    /// Dimensão padrão do problema (a esfera aceita qualquer n ≥ 1).
    pub fn dimensaoPadrao(f: Funcao) usize {
        return switch (f) {
            .esfera => 2,
            else => 2,
        };
    }

    /// Ponto inicial padrão sugerido (zeros, exceto quando indicado).
    pub fn pontoInicialPadrao(f: Funcao, alloc: std.mem.Allocator) ![]f64 {
        const n = f.dimensaoPadrao();
        const x0 = try alloc.alloc(f64, n);
        @memset(x0, 0);
        return x0;
    }
};

/// Avalia f(x). Pré-condição: x tem a dimensão exigida pela função
/// (2 para todas exceto a esfera, que aceita n ≥ 1).
pub fn avaliar(f: Funcao, x: []const f64) f64 {
    switch (f) {
        .esfera => {
            var soma: f64 = 0;
            for (x) |xi| soma += xi * xi;
            return soma;
        },
        .rosenbrock => {
            const a = x[0];
            const b = x[1];
            const d = b - a * a;
            return (1 - a) * (1 - a) + 100 * d * d;
        },
        .beale => {
            const a = x[0];
            const b = x[1];
            const t1 = 1.5 - a + a * b;
            const t2 = 2.25 - a + a * b * b;
            const t3 = 2.625 - a + a * b * b * b;
            return t1 * t1 + t2 * t2 + t3 * t3;
        },
        .himmelblau => {
            const a = x[0];
            const b = x[1];
            const u = a * a + b - 11;
            const v = a + b * b - 7;
            return u * u + v * v;
        },
        .booth => {
            const a = x[0];
            const b = x[1];
            const u = a + 2 * b - 7;
            const v = 2 * a + b - 5;
            return u * u + v * v;
        },
        .rastrigin => {
            var soma: f64 = 10 * @as(f64, @floatFromInt(x.len));
            for (x) |xi| soma += xi * xi - 10 * @cos(2 * std.math.pi * xi);
            return soma;
        },
        .ackley => {
            const n: f64 = @floatFromInt(x.len);
            var soma_quad: f64 = 0;
            var soma_cos: f64 = 0;
            for (x) |xi| {
                soma_quad += xi * xi;
                soma_cos += @cos(2 * std.math.pi * xi);
            }
            const termo1 = -20 * @exp(-0.2 * @sqrt(soma_quad / n));
            const termo2 = -@exp(soma_cos / n);
            return termo1 + termo2 + 20 + std.math.e;
        },
    }
}

/// Gradiente analítico (Ackley usa diferenças centrais). O chamador é dono
/// do slice retornado.
pub fn gradiente(f: Funcao, x: []const f64, alloc: std.mem.Allocator) ![]f64 {
    switch (f) {
        .ackley => return gradienteNumerico(f, x, alloc),
        else => {},
    }
    const g = try alloc.alloc(f64, x.len);
    switch (f) {
        .esfera => {
            for (x, 0..) |xi, i| g[i] = 2 * xi;
        },
        .rosenbrock => {
            const a = x[0];
            const b = x[1];
            g[0] = -2 * (1 - a) - 400 * a * (b - a * a);
            g[1] = 200 * (b - a * a);
        },
        .beale => {
            const a = x[0];
            const b = x[1];
            const t1 = 1.5 - a + a * b;
            const t2 = 2.25 - a + a * b * b;
            const t3 = 2.625 - a + a * b * b * b;
            g[0] = 2 * t1 * (b - 1) + 2 * t2 * (b * b - 1) + 2 * t3 * (b * b * b - 1);
            g[1] = 2 * t1 * a + 2 * t2 * 2 * a * b + 2 * t3 * 3 * a * b * b;
        },
        .himmelblau => {
            const a = x[0];
            const b = x[1];
            const u = a * a + b - 11;
            const v = a + b * b - 7;
            g[0] = 4 * a * u + 2 * v;
            g[1] = 2 * u + 4 * b * v;
        },
        .booth => {
            const a = x[0];
            const b = x[1];
            const u = a + 2 * b - 7;
            const v = 2 * a + b - 5;
            g[0] = 2 * u + 4 * v;
            g[1] = 4 * u + 2 * v;
        },
        .rastrigin => {
            for (x, 0..) |xi, i| g[i] = 2 * xi + 20 * std.math.pi * @sin(2 * std.math.pi * xi);
        },
        .ackley => unreachable,
    }
    return g;
}

/// Gradiente por diferenças centrais (h = 1e-6). Fallback e referência
/// para os testes do gradiente analítico.
pub fn gradienteNumerico(f: Funcao, x: []const f64, alloc: std.mem.Allocator) ![]f64 {
    const h: f64 = 1e-6;
    const g = try alloc.alloc(f64, x.len);
    var xp = try alloc.alloc(f64, x.len);
    defer alloc.free(xp);
    var xm = try alloc.alloc(f64, x.len);
    defer alloc.free(xm);
    @memcpy(xp, x);
    @memcpy(xm, x);
    for (x, 0..) |_, i| {
        xp[i] = x[i] + h;
        xm[i] = x[i] - h;
        g[i] = (avaliar(f, xp) - avaliar(f, xm)) / (2 * h);
        xp[i] = x[i];
        xm[i] = x[i];
    }
    return g;
}

/// Hessiana por diferenças centrais do gradiente (h = 1e-5).
/// Retorna uma matriz n×n achatada em ordem de linha. O chamador é dono.
pub fn hessianaNumerica(f: Funcao, x: []const f64, alloc: std.mem.Allocator) ![]f64 {
    const n = x.len;
    const h: f64 = 1e-5;
    const hess = try alloc.alloc(f64, n * n);
    var xp = try alloc.alloc(f64, n);
    defer alloc.free(xp);
    var xm = try alloc.alloc(f64, n);
    defer alloc.free(xm);
    @memcpy(xp, x);
    @memcpy(xm, x);
    for (0..n) |j| {
        xp[j] = x[j] + h;
        xm[j] = x[j] - h;
        const gp = try gradiente(f, xp, alloc);
        defer alloc.free(gp);
        const gm = try gradiente(f, xm, alloc);
        defer alloc.free(gm);
        for (0..n) |i| {
            hess[i * n + j] = (gp[i] - gm[i]) / (2 * h);
        }
        xp[j] = x[j];
        xm[j] = x[j];
    }
    return hess;
}

/// Norma do infinito de um vetor (máximo |v_i|).
pub fn normaInf(v: []const f64) f64 {
    var m: f64 = 0;
    for (v) |vi| m = @max(m, @abs(vi));
    return m;
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;
const expectApprox = std.testing.expectApproxEqAbs;

test "nomes das funções" {
    try expect(Funcao.deNome("rosenbrock") == .rosenbrock);
    try expect(Funcao.deNome("himmelblau") == .himmelblau);
    try expect(Funcao.deNome("inexistente") == null);
    try expect(std.mem.eql(u8, Funcao.esfera.nome(), "esfera"));
}

test "esfera: valor e gradiente" {
    const x = [_]f64{ 3, -4 };
    try expectApprox(avaliar(.esfera, &x), 25, 1e-12);
    try expectApprox(avaliar(.esfera, &[_]f64{ 0, 0 }), 0, 1e-12);
    const g = try gradiente(.esfera, &x, std.testing.allocator);
    defer std.testing.allocator.free(g);
    try expectApprox(g[0], 6, 1e-12);
    try expectApprox(g[1], -8, 1e-12);
}

test "rosenbrock: valor nos pontos conhecidos" {
    try expectApprox(avaliar(.rosenbrock, &[_]f64{ 1, 1 }), 0, 1e-12);
    try expectApprox(avaliar(.rosenbrock, &[_]f64{ 0, 0 }), 1, 1e-12);
    try expectApprox(avaliar(.rosenbrock, &[_]f64{ 0, 1 }), 101, 1e-12);
    const g = try gradiente(.rosenbrock, &[_]f64{ 0, 0 }, std.testing.allocator);
    defer std.testing.allocator.free(g);
    try expectApprox(g[0], -2, 1e-9);
    try expectApprox(g[1], 0, 1e-9);
    const gmin = try gradiente(.rosenbrock, &[_]f64{ 1, 1 }, std.testing.allocator);
    defer std.testing.allocator.free(gmin);
    try expectApprox(gmin[0], 0, 1e-9);
    try expectApprox(gmin[1], 0, 1e-9);
}

test "beale: mínimo em (3, 0.5)" {
    try expectApprox(avaliar(.beale, &[_]f64{ 3, 0.5 }), 0, 1e-12);
    const g = try gradiente(.beale, &[_]f64{ 3, 0.5 }, std.testing.allocator);
    defer std.testing.allocator.free(g);
    try expectApprox(g[0], 0, 1e-9);
    try expectApprox(g[1], 0, 1e-9);
}

test "himmelblau: mínimo 0 nos 4 pontos" {
    const pontos = [4][2]f64{
        .{ 3, 2 },
        .{ -2.805118, 3.131312 },
        .{ -3.779310, -3.283186 },
        .{ 3.584428, -1.848126 },
    };
    for (pontos) |p| {
        try expectApprox(avaliar(.himmelblau, &p), 0, 1e-6);
        const g = try gradiente(.himmelblau, &p, std.testing.allocator);
        defer std.testing.allocator.free(g);
        try expectApprox(g[0], 0, 1e-4);
        try expectApprox(g[1], 0, 1e-4);
    }
}

test "booth: mínimo em (1, 3)" {
    try expectApprox(avaliar(.booth, &[_]f64{ 1, 3 }), 0, 1e-12);
    const g = try gradiente(.booth, &[_]f64{ 1, 3 }, std.testing.allocator);
    defer std.testing.allocator.free(g);
    try expectApprox(g[0], 0, 1e-9);
    try expectApprox(g[1], 0, 1e-9);
}

test "rastrigin: mínimo em 0 e valor em (1, 1)" {
    try expectApprox(avaliar(.rastrigin, &[_]f64{ 0, 0 }), 0, 1e-12);
    try expectApprox(avaliar(.rastrigin, &[_]f64{ 1, 1 }), 2, 1e-12);
    try expectApprox(avaliar(.rastrigin, &[_]f64{ 0.5, 0.5 }), 40.5, 1e-12);
    const g = try gradiente(.rastrigin, &[_]f64{ 0.5, 0.5 }, std.testing.allocator);
    defer std.testing.allocator.free(g);
    try expectApprox(g[0], 1, 1e-6);
    try expectApprox(g[1], 1, 1e-6);
}

test "ackley: mínimo em 0" {
    try expectApprox(avaliar(.ackley, &[_]f64{ 0, 0 }), 0, 1e-12);
    try expect(avaliar(.ackley, &[_]f64{ 1, 1 }) > 3);
    const g = try gradiente(.ackley, &[_]f64{ 0.5, 0.5 }, std.testing.allocator);
    defer std.testing.allocator.free(g);
    // Gradiente numérico em (0.5, 0.5): simétrico e positivo.
    try expectApprox(g[0], g[1], 1e-6);
    try expect(g[0] > 0);
}

test "gradiente analítico confere com o numérico" {
    const funcoes = [_]Funcao{ .esfera, .rosenbrock, .beale, .himmelblau, .booth, .rastrigin };
    const ponto = [_]f64{ 0.7, -1.3 };
    for (funcoes) |f| {
        const ga = try gradiente(f, &ponto, std.testing.allocator);
        defer std.testing.allocator.free(ga);
        const gn = try gradienteNumerico(f, &ponto, std.testing.allocator);
        defer std.testing.allocator.free(gn);
        for (ga, gn) |a, n| try expectApprox(a, n, 1e-5);
    }
}

test "hessiana numérica da esfera é 2I" {
    const h = try hessianaNumerica(.esfera, &[_]f64{ 1, 2 }, std.testing.allocator);
    defer std.testing.allocator.free(h);
    try expectApprox(h[0], 2, 1e-4);
    try expectApprox(h[1], 0, 1e-4);
    try expectApprox(h[2], 0, 1e-4);
    try expectApprox(h[3], 2, 1e-4);
}

test "hessiana numérica de Rosenbrock em (1,1)" {
    // H(1,1) = [[802, -400], [-400, 200]]
    const h = try hessianaNumerica(.rosenbrock, &[_]f64{ 1, 1 }, std.testing.allocator);
    defer std.testing.allocator.free(h);
    try expectApprox(h[0], 802, 1e-2);
    try expectApprox(h[1], -400, 1e-2);
    try expectApprox(h[2], -400, 1e-2);
    try expectApprox(h[3], 200, 1e-2);
}
