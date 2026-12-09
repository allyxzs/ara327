#!/usr/bin/env python3
"""Gera os assets do ARA 327: demo.gif e print.png.

Desenha o contorno de Rosenbrock (cor por banda de log10 f, mesma paleta
do SVG gerado pelo Zig) e o caminho do Nelder-Mead sobre ele.

Uso: python3 tools/make_gifs.py
Saída: assets/demo.gif (480x320, 8 quadros) e assets/print.png (820x560).
"""
import math
import os

from PIL import Image, ImageDraw, ImageFont

AQUI = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(AQUI, "..", "assets")

# Paleta por banda de log10(f) — igual à de src/svg.zig.
BANDAS = [
    (10 ** -2, (8, 48, 107)),
    (10 ** -1, (8, 81, 156)),
    (10 ** 0, (33, 113, 181)),
    (10 ** 1, (66, 146, 198)),
    (10 ** 2, (107, 174, 214)),
    (10 ** 3, (158, 202, 225)),
    (10 ** 4, (198, 219, 239)),
    (10 ** 6, (222, 235, 247)),
    (float("inf"), (247, 251, 255)),
]


def rosenbrock(x, y):
    return (1 - x) ** 2 + 100 * (y - x * x) ** 2


def cor_de(f):
    for limite, cor in BANDAS:
        if f <= limite:
            return cor
    return BANDAS[-1][1]


def nelder_mead(f, x0, tol=1e-8, maxiter=1000):
    """Nelder-Mead espelhando src/metodos.zig. Devolve o caminho (melhor ponto por iteração)."""
    n = len(x0)
    simplex = [list(x0)]
    for i in range(n):
        v = list(x0)
        v[i] += 0.05 if x0[i] == 0 else 0.05 * abs(x0[i])
        simplex.append(v)
    valores = [f(*v) for v in simplex]
    caminho = [list(x0)]
    for _ in range(maxiter):
        ordem = sorted(range(n + 1), key=lambda i: valores[i])
        simplex = [simplex[i] for i in ordem]
        valores = [valores[i] for i in ordem]
        diametro = max(abs(simplex[i][j] - simplex[0][j]) for i in range(1, n + 1) for j in range(n))
        if diametro < tol and abs(valores[-1] - valores[0]) < tol:
            break
        centroide = [sum(simplex[i][j] for i in range(n)) / n for j in range(n)]
        pior = simplex[-1]
        refletido = [centroide[j] + (centroide[j] - pior[j]) for j in range(n)]
        f_ref = f(*refletido)
        if f_ref < valores[0]:
            expandido = [centroide[j] + 2 * (refletido[j] - centroide[j]) for j in range(n)]
            f_exp = f(*expandido)
            if f_exp < f_ref:
                simplex[-1], valores[-1] = expandido, f_exp
            else:
                simplex[-1], valores[-1] = refletido, f_ref
        elif f_ref < valores[-2]:
            simplex[-1], valores[-1] = refletido, f_ref
        else:
            if f_ref < valores[-1]:
                contraido = [centroide[j] + 0.5 * (refletido[j] - centroide[j]) for j in range(n)]
            else:
                contraido = [centroide[j] + 0.5 * (pior[j] - centroide[j]) for j in range(n)]
            f_con = f(*contraido)
            if f_con < min(f_ref, valores[-1]):
                simplex[-1], valores[-1] = contraido, f_con
            else:
                for i in range(1, n + 1):
                    simplex[i] = [simplex[0][j] + 0.5 * (simplex[i][j] - simplex[0][j]) for j in range(n)]
                    valores[i] = f(*simplex[i])
        melhor = min(range(n + 1), key=lambda i: valores[i])
        caminho.append(list(simplex[melhor]))
    return caminho


def fundo_contorno(largura, altura, dominio):
    """Imagem de fundo com o contorno de Rosenbrock."""
    x_min, x_max, y_min, y_max = dominio
    img = Image.new("RGB", (largura, altura), "white")
    px = img.load()
    for py in range(altura):
        y = y_max - (py + 0.5) * (y_max - y_min) / altura
        for pxx in range(largura):
            x = x_min + (pxx + 0.5) * (x_max - x_min) / largura
            px[pxx, py] = cor_de(rosenbrock(x, y))
    return img


def para_pixel(x, y, largura, altura, dominio):
    x_min, x_max, y_min, y_max = dominio
    px = (x - x_min) / (x_max - x_min) * largura
    py = (y_max - y) / (y_max - y_min) * altura
    return px, py


def desenha_caminho(img, caminho, dominio, ate=None):
    desenho = ImageDraw.Draw(img)
    largura, altura = img.size
    pontos = caminho if ate is None else caminho[:ate]
    xy = [para_pixel(x, y, largura, altura, dominio) for x, y in pontos]
    if len(xy) >= 2:
        desenho.line(xy, fill=(231, 76, 60), width=3)
    if xy:
        x0, y0 = xy[0]
        desenho.ellipse([x0 - 5, y0 - 5, x0 + 5, y0 + 5], fill=(39, 174, 96), outline="white")
        xf, yf = xy[-1]
        desenho.ellipse([xf - 5, yf - 5, xf + 5, yf + 5], fill=(231, 76, 60), outline="white")
    return img


def main():
    os.makedirs(ASSETS, exist_ok=True)
    dominio = (-1, 2, -0.5, 3)
    caminho = nelder_mead(rosenbrock, [0, 0])
    print("Nelder-Mead em Rosenbrock: {} iterações, fim em ({:.6f}, {:.6f}), f = {:.2e}".format(
        len(caminho) - 1, caminho[-1][0], caminho[-1][1], rosenbrock(*caminho[-1])))

    # demo.gif: 8 quadros, caminho progressivo.
    fundo = fundo_contorno(480, 320, dominio)
    quadros = []
    for k in range(8):
        ate = max(2, int(len(caminho) * (k + 1) / 8))
        quadro = fundo.copy()
        desenha_caminho(quadro, caminho, dominio, ate=ate)
        # Rótulo de iteração: além de informar, garante que quadros
        # consecutivos difiram mesmo quando o caminho já convergiu.
        rotulo = ImageDraw.Draw(quadro)
        rotulo.text((10, 300), "iteração {}/{}".format(ate - 1, len(caminho) - 1),
                    fill=(20, 20, 20))
        quadros.append(quadro.convert("P", palette=Image.ADAPTIVE))
    gif_path = os.path.join(ASSETS, "demo.gif")
    quadros[0].save(gif_path, save_all=True, append_images=quadros[1:], duration=400, loop=0)
    print("demo.gif:", os.path.getsize(gif_path), "bytes")

    # print.png: caminho completo, maior.
    fundo_grande = fundo_contorno(820, 560, dominio)
    desenha_caminho(fundo_grande, caminho, dominio)
    desenho = ImageDraw.Draw(fundo_grande)
    try:
        fonte = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 20)
    except OSError:
        fonte = ImageFont.load_default()
    desenho.text((12, 8), "ARA 327 — Nelder-Mead em Rosenbrock", fill=(20, 20, 20), font=fonte)
    png_path = os.path.join(ASSETS, "print.png")
    fundo_grande.save(png_path)
    print("print.png:", os.path.getsize(png_path), "bytes")


if __name__ == "__main__":
    main()
