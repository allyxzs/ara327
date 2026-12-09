//! Geração de SVGs: curva de convergência (escala log) e contorno 2D
//! com o caminho da otimização.

const std = @import("std");
const funcoes = @import("funcoes.zig");
const Funcao = funcoes.Funcao;

/// Domínio padrão do contorno para cada função: {x_min, x_max, y_min, y_max}.
pub fn dominioContorno(f: Funcao) [4]f64 {
    return switch (f) {
        .rosenbrock => .{ -1, 2, -0.5, 3 },
        .esfera => .{ -2, 2, -2, 2 },
        .beale => .{ -1, 4.5, -1, 1.5 },
        .himmelblau => .{ -4, 4, -4, 4 },
        .booth => .{ -2, 3, -1, 4 },
        .rastrigin => .{ -2, 2, -2, 2 },
        .ackley => .{ -2, 2, -2, 2 },
    };
}

/// Paleta de bandas por log10(f): do vale (escuro) ao alto (claro).
/// As bandas perto do mínimo são mais largas (2 ordens) porque o vale de
/// Rosenbrock é estreito demais para a grade de células.
fn corBanda(logf: f64) []const u8 {
    if (logf <= -2) return "#08306b";
    if (logf <= -1) return "#08519c";
    if (logf <= 0) return "#2171b5";
    if (logf <= 1) return "#4292c6";
    if (logf <= 2) return "#6baed6";
    if (logf <= 3) return "#9ecae1";
    if (logf <= 4) return "#c6dbef";
    if (logf <= 6) return "#deebf7";
    return "#f7fbff";
}

/// Curva de convergência: f por iteração em escala log10.
/// `historico` é o histórico de valores de f.
pub fn curvaConvergencia(historico: []const f64, titulo: []const u8, alloc: std.mem.Allocator) ![]u8 {
    const largura: f64 = 640;
    const altura: f64 = 360;
    const margem_esq: f64 = 70;
    const margem_dir: f64 = 20;
    const margem_sup: f64 = 40;
    const margem_inf: f64 = 40;
    const plot_larg = largura - margem_esq - margem_dir;
    const plot_alt = altura - margem_sup - margem_inf;

    var log_min: f64 = 0;
    var log_max: f64 = -16;
    for (historico) |v| {
        const l = @log10(@max(v, 1e-16));
        log_min = @min(log_min, l);
        log_max = @max(log_max, l);
    }
    // Margem visual de 1 ordem de grandeza em cada lado.
    log_min = @floor(log_min) - 1;
    log_max = @ceil(log_max) + 1;
    if (log_max - log_min < 2) log_max = log_min + 2;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.print(alloc, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{d:.0}\" height=\"{d:.0}\" viewBox=\"0 0 {d:.0} {d:.0}\">\n", .{ largura, altura, largura, altura });
    try out.print(alloc, "<rect width=\"100%\" height=\"100%\" fill=\"#ffffff\"/>\n", .{});
    try out.print(alloc, "<text x=\"{d:.0}\" y=\"22\" font-family=\"sans-serif\" font-size=\"16\" font-weight=\"bold\" fill=\"#222\">{s}</text>\n", .{ largura / 2, titulo });
    try out.print(alloc, "<text x=\"{d:.0}\" y=\"{d:.0}\" font-family=\"sans-serif\" font-size=\"12\" fill=\"#555\">iteração</text>\n", .{ largura / 2, altura - 8 });
    try out.print(alloc, "<text x=\"14\" y=\"{d:.0}\" font-family=\"sans-serif\" font-size=\"12\" fill=\"#555\" transform=\"rotate(-90 14 {d:.0})\">log10(f)</text>\n", .{ altura / 2, altura / 2 });

    // Grade horizontal nas potências de 10.
    var expoente: i32 = @intFromFloat(@floor(log_min));
    while (@as(f64, @floatFromInt(expoente)) <= log_max) : (expoente += 1) {
        const y = margem_sup + plot_alt * (1 - (@as(f64, @floatFromInt(expoente)) - log_min) / (log_max - log_min));
        try out.print(alloc, "<line x1=\"{d:.1}\" y1=\"{d:.1}\" x2=\"{d:.1}\" y2=\"{d:.1}\" stroke=\"#e0e0e0\" stroke-width=\"1\"/>\n", .{ margem_esq, y, largura - margem_dir, y });
        try out.print(alloc, "<text x=\"{d:.1}\" y=\"{d:.1}\" font-family=\"sans-serif\" font-size=\"11\" fill=\"#777\" text-anchor=\"end\">10^{d}</text>\n", .{ margem_esq - 6, y + 4, expoente });
    }

    // Polilinha da curva.
    const n = historico.len;
    try out.appendSlice(alloc, "<polyline fill=\"none\" stroke=\"#e74c3c\" stroke-width=\"2\" points=\"");
    for (historico, 0..) |v, i| {
        const x = margem_esq + plot_larg * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(@max(n - 1, 1)));
        const l = @log10(@max(v, 1e-16));
        const y = margem_sup + plot_alt * (1 - (l - log_min) / (log_max - log_min));
        try out.print(alloc, "{d:.1},{d:.1} ", .{ x, y });
    }
    try out.appendSlice(alloc, "\"/>\n");
    // Marcadores de início e fim.
    if (n > 0) {
        const l0 = @log10(@max(historico[0], 1e-16));
        const y0 = margem_sup + plot_alt * (1 - (l0 - log_min) / (log_max - log_min));
        try out.print(alloc, "<circle cx=\"{d:.1}\" cy=\"{d:.1}\" r=\"4\" fill=\"#27ae60\"/>\n", .{ margem_esq, y0 });
        const lf = @log10(@max(historico[n - 1], 1e-16));
        const yf = margem_sup + plot_alt * (1 - (lf - log_min) / (log_max - log_min));
        const xf = margem_esq + plot_larg;
        try out.print(alloc, "<circle cx=\"{d:.1}\" cy=\"{d:.1}\" r=\"4\" fill=\"#e74c3c\" stroke=\"#fff\" stroke-width=\"1\"/>\n", .{ xf, yf });
        try out.print(alloc, "<text x=\"{d:.1}\" y=\"{d:.1}\" font-family=\"sans-serif\" font-size=\"11\" fill=\"#555\">f inicial: {d:.3} → f final: {d:.3}</text>\n", .{ margem_esq, margem_sup - 10, historico[0], historico[n - 1] });
    }
    try out.appendSlice(alloc, "</svg>\n");
    return out.toOwnedSlice(alloc);
}

/// Contorno 2D da função com o caminho da otimização.
/// `caminho` é um array achatado de pontos 2D (x0, y0, x1, y1, ...).
pub fn contorno(
    f: Funcao,
    caminho: []const f64,
    titulo: []const u8,
    alloc: std.mem.Allocator,
) ![]u8 {
    const largura: f64 = 640;
    const altura: f64 = 480;
    const margem: f64 = 30;
    const plot_larg = largura - 2 * margem;
    const plot_alt = altura - 2 * margem - 20;
    const dom = dominioContorno(f);
    const x_min = dom[0];
    const x_max = dom[1];
    const y_min = dom[2];
    const y_max = dom[3];
    const cols: usize = 120;
    const linhas: usize = 90;
    const cel_larg = plot_larg / @as(f64, @floatFromInt(cols));
    const cel_alt = plot_alt / @as(f64, @floatFromInt(linhas));

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.print(alloc, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{d:.0}\" height=\"{d:.0}\" viewBox=\"0 0 {d:.0} {d:.0}\">\n", .{ largura, altura, largura, altura });
    try out.print(alloc, "<rect width=\"100%\" height=\"100%\" fill=\"#ffffff\"/>\n", .{});
    try out.print(alloc, "<text x=\"{d:.0}\" y=\"22\" font-family=\"sans-serif\" font-size=\"16\" font-weight=\"bold\" fill=\"#222\" text-anchor=\"middle\">{s}</text>\n", .{ largura / 2, titulo });

    // Células do contorno, com fusão horizontal de mesma cor.
    for (0..linhas) |linha| {
        const y_centro = y_max - (@as(f64, @floatFromInt(linha)) + 0.5) * (y_max - y_min) / @as(f64, @floatFromInt(linhas));
        var col: usize = 0;
        while (col < cols) {
            const x_centro = x_min + (@as(f64, @floatFromInt(col)) + 0.5) * (x_max - x_min) / @as(f64, @floatFromInt(cols));
            const p = [_]f64{ x_centro, y_centro };
            const cor = corBanda(@log10(@max(funcoes.avaliar(f, &p), 1e-16)));
            var fim = col + 1;
            while (fim < cols) {
                const x2 = x_min + (@as(f64, @floatFromInt(fim)) + 0.5) * (x_max - x_min) / @as(f64, @floatFromInt(cols));
                const p2 = [_]f64{ x2, y_centro };
                if (!std.mem.eql(u8, corBanda(@log10(@max(funcoes.avaliar(f, &p2), 1e-16))), cor)) break;
                fim += 1;
            }
            const sx = margem + @as(f64, @floatFromInt(col)) * cel_larg;
            const sy = margem + 20 + @as(f64, @floatFromInt(linha)) * cel_alt;
            const larg = @as(f64, @floatFromInt(fim - col)) * cel_larg;
            try out.print(alloc, "<rect x=\"{d:.2}\" y=\"{d:.2}\" width=\"{d:.2}\" height=\"{d:.2}\" fill=\"{s}\"/>\n", .{ sx, sy, larg, cel_alt + 0.5, cor });
            col = fim;
        }
    }

    // Caminho da otimização.
    if (caminho.len >= 4) {
        try out.appendSlice(alloc, "<polyline fill=\"none\" stroke=\"#e74c3c\" stroke-width=\"2.5\" stroke-linejoin=\"round\" points=\"");
        var i: usize = 0;
        while (i + 1 < caminho.len) : (i += 2) {
            const sx = margem + (caminho[i] - x_min) / (x_max - x_min) * plot_larg;
            const sy = margem + 20 + (y_max - caminho[i + 1]) / (y_max - y_min) * plot_alt;
            try out.print(alloc, "{d:.1},{d:.1} ", .{ sx, sy });
        }
        try out.appendSlice(alloc, "\"/>\n");
        // Marcador de início (verde) e de fim (vermelho com borda).
        const sx0 = margem + (caminho[0] - x_min) / (x_max - x_min) * plot_larg;
        const sy0 = margem + 20 + (y_max - caminho[1]) / (y_max - y_min) * plot_alt;
        try out.print(alloc, "<circle cx=\"{d:.1}\" cy=\"{d:.1}\" r=\"5\" fill=\"#27ae60\" stroke=\"#fff\" stroke-width=\"1.5\"/>\n", .{ sx0, sy0 });
        const ultimo = caminho.len - 2;
        const sxf = margem + (caminho[ultimo] - x_min) / (x_max - x_min) * plot_larg;
        const syf = margem + 20 + (y_max - caminho[ultimo + 1]) / (y_max - y_min) * plot_alt;
        try out.print(alloc, "<circle cx=\"{d:.1}\" cy=\"{d:.1}\" r=\"5\" fill=\"#e74c3c\" stroke=\"#fff\" stroke-width=\"1.5\"/>\n", .{ sxf, syf });
    }

    // Moldura e rótulos dos eixos.
    try out.print(alloc, "<rect x=\"{d:.1}\" y=\"{d:.1}\" width=\"{d:.1}\" height=\"{d:.1}\" fill=\"none\" stroke=\"#333\" stroke-width=\"1.5\"/>\n", .{ margem, margem + 20, plot_larg, plot_alt });
    try out.print(alloc, "<text x=\"{d:.1}\" y=\"{d:.1}\" font-family=\"sans-serif\" font-size=\"11\" fill=\"#555\">x: {d:.1} a {d:.1}</text>\n", .{ margem, altura - 6, x_min, x_max });
    try out.print(alloc, "<text x=\"{d:.1}\" y=\"{d:.1}\" font-family=\"sans-serif\" font-size=\"11\" fill=\"#555\">y: {d:.1} a {d:.1}</text>\n", .{ largura - margem - 90, altura - 6, y_min, y_max });
    try out.appendSlice(alloc, "</svg>\n");
    return out.toOwnedSlice(alloc);
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;

test "curva de convergência gera SVG válido" {
    const hist = [_]f64{ 1.0, 0.1, 0.001, 1e-8 };
    const svg = try curvaConvergencia(&hist, "Teste", std.testing.allocator);
    defer std.testing.allocator.free(svg);
    try expect(std.mem.startsWith(u8, svg, "<svg"));
    try expect(std.mem.endsWith(u8, svg, "</svg>\n"));
    try expect(std.mem.indexOf(u8, svg, "polyline") != null);
    try expect(std.mem.indexOf(u8, svg, "log10(f)") != null);
}

test "curva com f = 0 não quebra (log clampado)" {
    const hist = [_]f64{ 9.0, 0.0 };
    const svg = try curvaConvergencia(&hist, "Teste", std.testing.allocator);
    defer std.testing.allocator.free(svg);
    try expect(std.mem.indexOf(u8, svg, "nan") == null);
    try expect(std.mem.indexOf(u8, svg, "inf") == null);
}

test "contorno de Rosenbrock gera SVG com caminho" {
    const caminho = [_]f64{ 0, 0, 0.5, 0.2, 1, 1 };
    const svg = try contorno(.rosenbrock, &caminho, "Rosenbrock", std.testing.allocator);
    defer std.testing.allocator.free(svg);
    try expect(std.mem.startsWith(u8, svg, "<svg"));
    try expect(std.mem.endsWith(u8, svg, "</svg>\n"));
    try expect(std.mem.indexOf(u8, svg, "polyline") != null);
    try expect(std.mem.indexOf(u8, svg, "<rect") != null);
    // O vale (1,1) deve ser azul escuro.
    try expect(std.mem.indexOf(u8, svg, "#08306b") != null);
}

test "contorno sem caminho não tem polyline" {
    const svg = try contorno(.esfera, &[_]f64{}, "Esfera", std.testing.allocator);
    defer std.testing.allocator.free(svg);
    try expect(std.mem.indexOf(u8, svg, "polyline") == null);
    try expect(std.mem.indexOf(u8, svg, "<rect") != null);
}

test "domínios de contorno cobrem o mínimo" {
    const funcoes_lista = [_]Funcao{ .rosenbrock, .beale, .himmelblau, .booth };
    const minimos = [_][2]f64{ .{ 1, 1 }, .{ 3, 0.5 }, .{ 3, 2 }, .{ 1, 3 } };
    for (funcoes_lista, minimos) |f, m| {
        const d = dominioContorno(f);
        try expect(m[0] >= d[0] and m[0] <= d[1]);
        try expect(m[1] >= d[2] and m[1] <= d[3]);
    }
}
