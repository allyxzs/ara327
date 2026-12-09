//! Servidor web local (127.0.0.1:3270) sobre std.http.Server.
//!
//! A lógica de roteamento vive em `tratarRequisicao`, que é pura e testável
//! sem socket: recebe método + alvo e devolve status, content-type e corpo.

const std = @import("std");
const funcoes = @import("funcoes.zig");
const metodos = @import("metodos.zig");
const lp = @import("lp.zig");
const svg = @import("svg.zig");
const json = @import("json.zig");

/// Resposta HTTP produzida pelo roteador (o chamador é dono de `corpo`).
pub const Resposta = struct {
    status: std.http.Status,
    content_type: []const u8,
    corpo: []u8,
};

/// Página inicial (pt-BR).
pub const pagina_html: []const u8 =
    \\<!DOCTYPE html>
    \\<html lang="pt-BR">
    \\<head>
    \\<meta charset="utf-8">
    \\<title>ARA 327 — Otimização Numérica</title>
    \\<style>
    \\body { font-family: sans-serif; max-width: 860px; margin: 2em auto; padding: 0 1em; color: #222; }
    \\h1 { color: #1a5276; } h2 { color: #2e86c1; }
    \\code { background: #eef; padding: 0.1em 0.3em; border-radius: 3px; }
    \\pre { background: #f4f6f7; padding: 1em; border-radius: 6px; overflow-x: auto; }
    \\label { display: inline-block; margin: 0.3em 0.6em 0.3em 0; }
    \\button { background: #2e86c1; color: #fff; border: 0; border-radius: 4px; padding: 0.5em 1em; cursor: pointer; }
    \\img { max-width: 100%; border: 1px solid #ddd; border-radius: 6px; }
    \\</style>
    \\</head>
    \\<body>
    \\<h1>ARA 327 — Otimização Numérica</h1>
    \\<p><em>“Toda função tem um vale.”</em> Agente de otimização numérica em Zig: gradiente descendente, Newton, seção áurea, Nelder-Mead e simplex para programação linear.</p>
    \\<h2>Minimizar</h2>
    \\<form id="form">
    \\<label>Função: <select id="f">
    \\<option value="rosenbrock">rosenbrock</option>
    \\<option value="esfera">esfera</option>
    \\<option value="beale">beale</option>
    \\<option value="himmelblau">himmelblau</option>
    \\<option value="booth">booth</option>
    \\<option value="rastrigin">rastrigin</option>
    \\<option value="ackley">ackley</option>
    \\</select></label>
    \\<label>Método: <select id="metodo">
    \\<option value="nelder-mead">nelder-mead</option>
    \\<option value="gradiente">gradiente</option>
    \\<option value="newton">newton</option>
    \\<option value="secao-aurea">secao-aurea</option>
    \\</select></label>
    \\<label>Ponto inicial: <input id="x0" value="0,0" size="10"></label>
    \\<button type="submit">Minimizar</button>
    \\</form>
    \\<pre id="saida">Escolha uma função e um método e clique em Minimizar.</pre>
    \\<h2>Contorno de Rosenbrock com o caminho do Nelder-Mead</h2>
    \\<img src="/api/contorno.svg?f=rosenbrock&amp;metodo=nelder-mead&amp;x0=0,0" alt="Contorno de Rosenbrock">
    \\<h2>Curva de convergência</h2>
    \\<img src="/api/curva.svg?f=rosenbrock&amp;metodo=nelder-mead&amp;x0=0,0" alt="Curva de convergência">
    \\<h2>API</h2>
    \\<ul>
    \\<li><code>GET /api/minimizar?f=rosenbrock&amp;metodo=nelder-mead&amp;x0=0,0</code> — JSON com ponto, valor, iterações, convergência e histórico.</li>
    \\<li><code>GET /api/curva.svg?f=...&amp;metodo=...&amp;x0=...</code> — curva de convergência em SVG (escala log).</li>
    \\<li><code>GET /api/contorno.svg?f=...&amp;metodo=...&amp;x0=...</code> — curvas de nível com o caminho percorrido.</li>
    \\<li><code>GET /api/lp</code> — resultado do simplex no exemplo (max 3x+2y).</li>
    \\</ul>
    \\<p>ARA 327 · por allyxzs · licença MIT</p>
    \\<script>
    \\document.getElementById("form").addEventListener("submit", async (e) => {
    \\  e.preventDefault();
    \\  const f = document.getElementById("f").value;
    \\  const metodo = document.getElementById("metodo").value;
    \\  const x0 = document.getElementById("x0").value;
    \\  const r = await fetch("/api/minimizar?f=" + f + "&metodo=" + metodo + "&x0=" + encodeURIComponent(x0));
    \\  const texto = await r.text();
    \\  document.getElementById("saida").textContent = texto;
    \\});
    \\</script>
    \\</body>
    \\</html>
;

/// Extrai um parâmetro da query string (sem decodificação de URL).
fn parametro(query: []const u8, nome: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, query, '&');
    while (it.next()) |par| {
        const eq = std.mem.indexOfScalar(u8, par, '=') orelse continue;
        if (std.mem.eql(u8, par[0..eq], nome)) return par[eq + 1 ..];
    }
    return null;
}

/// Parâmetros de minimização já validados.
const Parametros = struct {
    funcao: funcoes.Funcao,
    metodo: metodos.Metodo,
    x0: []f64,
    tol: f64,
    maxiter: usize,
};

const ErroParametro = error{
    ParametroAusente,
    FuncaoInvalida,
    MetodoInvalido,
    PontoInvalido,
    ToleranciaInvalida,
    MaxiterInvalido,
    OutOfMemory,
};

fn parsePonto(texto: []const u8, alloc: std.mem.Allocator) ![]f64 {
    var lista: std.ArrayList(f64) = .empty;
    errdefer lista.deinit(alloc);
    var it = std.mem.splitScalar(u8, texto, ',');
    while (it.next()) |parte| {
        const v = std.fmt.parseFloat(f64, std.mem.trim(u8, parte, " ")) catch return error.PontoInvalido;
        try lista.append(alloc, v);
    }
    if (lista.items.len == 0) return error.PontoInvalido;
    return lista.toOwnedSlice(alloc);
}

fn parseParametros(query: []const u8, alloc: std.mem.Allocator) ErroParametro!Parametros {
    const nome_f = parametro(query, "f") orelse return error.ParametroAusente;
    const nome_m = parametro(query, "metodo") orelse return error.ParametroAusente;
    const f = funcoes.Funcao.deNome(nome_f) orelse return error.FuncaoInvalida;
    const m = metodos.Metodo.deNome(nome_m) orelse return error.MetodoInvalido;

    var x0: []f64 = undefined;
    if (parametro(query, "x0")) |texto| {
        x0 = parsePonto(texto, alloc) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.PontoInvalido,
        };
    } else {
        x0 = try f.pontoInicialPadrao(alloc);
    }
    errdefer alloc.free(x0);

    // Validação de dimensão: funções 2D exigem exatamente 2 coordenadas.
    if (f != .esfera and x0.len != 2) return error.PontoInvalido;
    if (f == .esfera and x0.len == 0) return error.PontoInvalido;

    var tol: f64 = 1e-8;
    if (parametro(query, "tol")) |texto| {
        tol = std.fmt.parseFloat(f64, texto) catch return error.ToleranciaInvalida;
        if (!(tol > 0) or std.math.isNan(tol)) return error.ToleranciaInvalida;
    }
    var maxiter: usize = 1000;
    if (parametro(query, "maxiter")) |texto| {
        maxiter = std.fmt.parseInt(usize, texto, 10) catch return error.MaxiterInvalido;
        if (maxiter == 0) return error.MaxiterInvalido;
    }
    return .{ .funcao = f, .metodo = m, .x0 = x0, .tol = tol, .maxiter = maxiter };
}

/// Roteador puro: método + alvo → resposta. Não usa socket (testável).
pub fn tratarRequisicao(
    metodo_http: std.http.Method,
    alvo: []const u8,
    alloc: std.mem.Allocator,
) !Resposta {
    if (metodo_http != .GET) {
        return .{
            .status = .method_not_allowed,
            .content_type = "application/json; charset=utf-8",
            .corpo = try json.erroJson("método não permitido: use GET", alloc),
        };
    }
    const q = std.mem.indexOfScalar(u8, alvo, '?');
    const caminho = if (q) |i| alvo[0..i] else alvo;
    const query = if (q) |i| alvo[i + 1 ..] else "";

    if (std.mem.eql(u8, caminho, "/")) {
        return .{
            .status = .ok,
            .content_type = "text/html; charset=utf-8",
            .corpo = try alloc.dupe(u8, pagina_html),
        };
    }

    if (std.mem.eql(u8, caminho, "/api/lp")) {
        var r = try lp.resolverExemplo(alloc);
        defer r.deinit(alloc);
        return .{
            .status = .ok,
            .content_type = "application/json; charset=utf-8",
            .corpo = try json.lpJson(&r, alloc),
        };
    }

    if (std.mem.eql(u8, caminho, "/api/minimizar") or
        std.mem.eql(u8, caminho, "/api/curva.svg") or
        std.mem.eql(u8, caminho, "/api/contorno.svg"))
    {
        const params = parseParametros(query, alloc) catch |e| {
            const msg: []const u8 = switch (e) {
                error.ParametroAusente => "parâmetros obrigatórios: f e metodo",
                error.FuncaoInvalida => "função inválida (esfera, rosenbrock, beale, himmelblau, booth, rastrigin, ackley)",
                error.MetodoInvalido => "método inválido (gradiente, newton, nelder-mead, secao-aurea)",
                error.PontoInvalido => "x0 inválido: use coordenadas separadas por vírgula, ex. 0,0",
                error.ToleranciaInvalida => "tol inválida: use um número positivo, ex. 1e-8",
                error.MaxiterInvalido => "maxiter inválido: use um inteiro positivo",
                error.OutOfMemory => return error.OutOfMemory,
            };
            return .{
                .status = .bad_request,
                .content_type = "application/json; charset=utf-8",
                .corpo = try json.erroJson(msg, alloc),
            };
        };
        defer alloc.free(params.x0);

        // Seção áurea usa --x0 como intervalo [a, b] na API também: aqui o
        // x0 é o ponto base e o intervalo é [-5, 5], como no CLI.
        var resultado = try metodos.minimizar(params.funcao, params.metodo, params.x0, params.tol, params.maxiter, alloc);
        defer resultado.deinit(alloc);

        if (std.mem.eql(u8, caminho, "/api/minimizar")) {
            return .{
                .status = .ok,
                .content_type = "application/json; charset=utf-8",
                .corpo = try json.resultadoJson(params.funcao, params.metodo, &resultado, alloc),
            };
        }
        if (std.mem.eql(u8, caminho, "/api/curva.svg")) {
            const titulo = try std.fmt.allocPrint(alloc, "Convergência — {s} ({s})", .{ params.funcao.nome(), params.metodo.nome() });
            defer alloc.free(titulo);
            return .{
                .status = .ok,
                .content_type = "image/svg+xml; charset=utf-8",
                .corpo = try svg.curvaConvergencia(resultado.historico, titulo, alloc),
            };
        }
        const titulo = try std.fmt.allocPrint(alloc, "Contorno — {s} ({s})", .{ params.funcao.nome(), params.metodo.nome() });
        defer alloc.free(titulo);
        return .{
            .status = .ok,
            .content_type = "image/svg+xml; charset=utf-8",
            .corpo = try svg.contorno(params.funcao, resultado.caminho, titulo, alloc),
        };
    }

    return .{
        .status = .not_found,
        .content_type = "application/json; charset=utf-8",
        .corpo = try json.erroJson("rota desconhecida", alloc),
    };
}

/// Sobe o servidor em 127.0.0.1:porta e atende uma requisição por conexão.
/// Roda para sempre (o processo é encerrado com Ctrl+C / SIGTERM).
pub fn servir(io: std.Io, porta: u16, alloc: std.mem.Allocator) !void {
    const endereco = try std.Io.net.IpAddress.parse("127.0.0.1", porta);
    var servidor = try std.Io.net.IpAddress.listen(&endereco, io, .{ .reuse_address = true });
    defer servidor.deinit(io);
    std.debug.print("ARA 327 servindo em http://127.0.0.1:{d}/\n", .{porta});
    while (true) {
        const stream = servidor.accept(io) catch continue;
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();
        var buf_entrada: [8192]u8 = undefined;
        var buf_saida: [8192]u8 = undefined;
        var leitor = stream.reader(io, &buf_entrada);
        var escritor = stream.writer(io, &buf_saida);
        var http_server = std.http.Server.init(&leitor.interface, &escritor.interface);
        var requisicao = http_server.receiveHead() catch {
            stream.close(io);
            continue;
        };
        const resp = tratarRequisicao(requisicao.head.method, requisicao.head.target, a) catch {
            stream.close(io);
            continue;
        };
        requisicao.respond(resp.corpo, .{
            .status = resp.status,
            .keep_alive = false,
            .extra_headers = &.{
                .{ .name = "content-type", .value = resp.content_type },
            },
        }) catch {};
        stream.close(io);
    }
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;

test "GET / devolve 200 e HTML" {
    const r = try tratarRequisicao(.GET, "/", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .ok);
    try expect(std.mem.eql(u8, r.content_type, "text/html; charset=utf-8"));
    try expect(std.mem.indexOf(u8, r.corpo, "ARA 327") != null);
    try expect(std.mem.indexOf(u8, r.corpo, "/api/minimizar") != null);
}

test "GET /api/minimizar devolve JSON válido" {
    const r = try tratarRequisicao(.GET, "/api/minimizar?f=rosenbrock&metodo=nelder-mead&x0=0,0", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .ok);
    try expect(std.mem.eql(u8, r.content_type, "application/json; charset=utf-8"));
    try expect(std.mem.indexOf(u8, r.corpo, "\"convergiu\"") != null);
    try expect(std.mem.indexOf(u8, r.corpo, "\"historico\"") != null);
}

test "parâmetro ausente devolve 400" {
    const r = try tratarRequisicao(.GET, "/api/minimizar?f=rosenbrock", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .bad_request);
    try expect(std.mem.indexOf(u8, r.corpo, "erro") != null);
}

test "função inválida devolve 400" {
    const r = try tratarRequisicao(.GET, "/api/minimizar?f=banana&metodo=nelder-mead", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .bad_request);
}

test "método inválido devolve 400" {
    const r = try tratarRequisicao(.GET, "/api/minimizar?f=esfera&metodo=banana", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .bad_request);
}

test "x0 inválido devolve 400" {
    const r = try tratarRequisicao(.GET, "/api/minimizar?f=esfera&metodo=gradiente&x0=abc", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .bad_request);
}

test "rota desconhecida devolve 404" {
    const r = try tratarRequisicao(.GET, "/api/inexistente", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .not_found);
}

test "POST devolve 405" {
    const r = try tratarRequisicao(.POST, "/", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .method_not_allowed);
}

test "GET /api/lp devolve o ótimo 12" {
    const r = try tratarRequisicao(.GET, "/api/lp", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .ok);
    try expect(std.mem.indexOf(u8, r.corpo, "\"valor\": 12") != null);
}

test "GET /api/curva.svg devolve SVG" {
    const r = try tratarRequisicao(.GET, "/api/curva.svg?f=rosenbrock&metodo=nelder-mead&x0=0,0", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .ok);
    try expect(std.mem.eql(u8, r.content_type, "image/svg+xml; charset=utf-8"));
    try expect(std.mem.startsWith(u8, r.corpo, "<svg"));
}

test "GET /api/contorno.svg devolve SVG com caminho" {
    const r = try tratarRequisicao(.GET, "/api/contorno.svg?f=rosenbrock&metodo=nelder-mead&x0=0,0", std.testing.allocator);
    defer std.testing.allocator.free(r.corpo);
    try expect(r.status == .ok);
    try expect(std.mem.eql(u8, r.content_type, "image/svg+xml; charset=utf-8"));
    try expect(std.mem.indexOf(u8, r.corpo, "polyline") != null);
}
