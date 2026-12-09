//! Simplex para programação linear (método do tableau).
//!
//! Maximiza cᵀx sujeito a Ax ≤ b, x ≥ 0, com b ≥ 0 (o que garante que a
//! base inicial das variáveis de folga é viável). Usa a regra de Bland
//! (menor índice) para escolher a variável que entra e a que sai, o que
//! evita ciclos.

const std = @import("std");

/// Estado da solução.
pub const Status = enum {
    otimo,
    ilimitado,
};

/// Resultado do simplex.
pub const LpResultado = struct {
    /// Valores das variáveis de decisão (o chamador é dono).
    ponto: []f64,
    /// Valor ótimo de cᵀx.
    valor: f64,
    status: Status,

    pub fn deinit(self: *LpResultado, alloc: std.mem.Allocator) void {
        alloc.free(self.ponto);
        self.* = undefined;
    }
};

/// Exemplo do demo: max 3x + 2y s.a. x + y ≤ 4, x + 2y ≤ 6, x, y ≥ 0.
/// Ótimo: (4, 0), valor 12.
pub fn resolverExemplo(alloc: std.mem.Allocator) !LpResultado {
    const c = [_]f64{ 3, 2 };
    const linha1 = [_]f64{ 1, 1 };
    const linha2 = [_]f64{ 1, 2 };
    const a = [_][]const f64{ &linha1, &linha2 };
    const b = [_]f64{ 4, 6 };
    return resolver(&c, &a, &b, alloc);
}

/// Maximiza cᵀx sujeito a Ax ≤ b, x ≥ 0. Exige b ≥ 0 em todas as linhas.
pub fn resolver(
    c: []const f64,
    a: []const []const f64,
    b: []const f64,
    alloc: std.mem.Allocator,
) !LpResultado {
    const n = c.len; // variáveis de decisão
    const m = a.len; // restrições
    const cols = n + m + 1; // + folgas + RHS
    const linhas = m + 1; // + linha objetivo

    // Tableau: linha 0 = objetivo, linhas 1..m = restrições.
    var tab = try alloc.alloc(f64, linhas * cols);
    defer alloc.free(tab);
    @memset(tab, 0);
    // Linha objetivo: -c (maximização), folgas 0, RHS 0.
    for (c, 0..) |ci, j| tab[j] = -ci;
    for (0..m) |i| {
        const linha = (i + 1) * cols;
        for (a[i], 0..) |aij, j| tab[linha + j] = aij;
        tab[linha + n + i] = 1; // variável de folga
        tab[linha + cols - 1] = b[i];
    }

    // Base inicial: as variáveis de folga.
    var base = try alloc.alloc(usize, m);
    defer alloc.free(base);
    for (0..m) |i| base[i] = n + i;

    var iter: usize = 0;
    while (iter < 10000) : (iter += 1) {
        // Variável que entra: primeiro coeficiente negativo na linha
        // objetivo (regra de Bland).
        var entra: ?usize = null;
        for (0..n + m) |j| {
            if (tab[j] < -1e-12) {
                entra = j;
                break;
            }
        }
        const j_entra = entra orelse break; // ótimo: nenhum coeficiente negativo

        // Variável que sai: menor razão RHS/coeficiente positivo
        // (desempate pelo menor índice da base — regra de Bland).
        var sai: ?usize = null;
        var melhor_razao: f64 = std.math.inf(f64);
        for (0..m) |i| {
            const coef = tab[(i + 1) * cols + j_entra];
            if (coef <= 1e-12) continue;
            const razao = tab[(i + 1) * cols + cols - 1] / coef;
            if (razao < melhor_razao - 1e-12 or
                (@abs(razao - melhor_razao) <= 1e-12 and (sai == null or base[i] < base[sai.?])))
            {
                melhor_razao = razao;
                sai = i;
            }
        }
        const i_sai = sai orelse return .{
            .ponto = try alloc.alloc(f64, n),
            .valor = std.math.inf(f64),
            .status = .ilimitado,
        };

        // Pivô.
        const linha_pivo = (i_sai + 1) * cols;
        const pivo = tab[linha_pivo + j_entra];
        for (0..cols) |j| tab[linha_pivo + j] /= pivo;
        for (0..linhas) |i| {
            if (i == i_sai + 1) continue;
            const fator = tab[i * cols + j_entra];
            if (fator == 0) continue;
            for (0..cols) |j| tab[i * cols + j] -= fator * tab[linha_pivo + j];
        }
        base[i_sai] = j_entra;
    }

    // Extrai a solução.
    const ponto = try alloc.alloc(f64, n);
    @memset(ponto, 0);
    for (0..m) |i| {
        if (base[i] < n) ponto[base[i]] = tab[(i + 1) * cols + cols - 1];
    }
    var valor: f64 = 0;
    for (c, ponto) |ci, xi| valor += ci * xi;
    return .{ .ponto = ponto, .valor = valor, .status = .otimo };
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;
const expectApprox = std.testing.expectApproxEqAbs;

test "exemplo do demo: max 3x+2y dá (4, 0) e valor 12" {
    var r = try resolverExemplo(std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.status == .otimo);
    try expectApprox(r.ponto[0], 4, 1e-9);
    try expectApprox(r.ponto[1], 0, 1e-9);
    try expectApprox(r.valor, 12, 1e-9);
}

test "max x+y s.a. x+2y≤4, 2x+y≤4 dá (4/3, 4/3)" {
    const c = [_]f64{ 1, 1 };
    const l1 = [_]f64{ 1, 2 };
    const l2 = [_]f64{ 2, 1 };
    const a = [_][]const f64{ &l1, &l2 };
    const b = [_]f64{ 4, 4 };
    var r = try resolver(&c, &a, &b, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.status == .otimo);
    try expectApprox(r.ponto[0], 4.0 / 3.0, 1e-9);
    try expectApprox(r.ponto[1], 4.0 / 3.0, 1e-9);
    try expectApprox(r.valor, 8.0 / 3.0, 1e-9);
}

test "problema ilimitado é detectado" {
    // max x + y s.a. x − y ≤ 1, x, y ≥ 0 (x pode crescer sem limite).
    const c = [_]f64{ 1, 1 };
    const l1 = [_]f64{ 1, -1 };
    const a = [_][]const f64{&l1};
    const b = [_]f64{1};
    var r = try resolver(&c, &a, &b, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.status == .ilimitado);
}

test "max 5x+4y s.a. x+y≤5, 2x+y≤8" {
    // Vértices: (0,0)=0, (4,0)=20, (0,5)=20, (3,2)=23 → ótimo (3,2), 23.
    const c = [_]f64{ 5, 4 };
    const l1 = [_]f64{ 1, 1 };
    const l2 = [_]f64{ 2, 1 };
    const a = [_][]const f64{ &l1, &l2 };
    const b = [_]f64{ 5, 8 };
    var r = try resolver(&c, &a, &b, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.status == .otimo);
    try expectApprox(r.ponto[0], 3, 1e-9);
    try expectApprox(r.ponto[1], 2, 1e-9);
    try expectApprox(r.valor, 23, 1e-9);
}
