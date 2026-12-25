// O botao da barra de menus: o texto (bolinha e/ou numero) ou o desenho dos
// estilos sem numero (so a bolinha e o velocimetro), feito a mao em vetor.

import AppKit

/// Imagem dos estilos sem numero. A descricao (VoiceOver) e montada na hora
/// em que alguem pergunta: a latencia muda a cada 2 s e a imagem so e refeita
/// quando a cor muda.
final class IconeBarra: NSImage {
    override var accessibilityDescription: String? {
        get { Thread.isMainThread ? MainActor.assumeIsolated { App.descricao() } : nil }
        set {}
    }
}

/// Cor do que a barra mostra: cinza medindo, vermelho sem internet, senao a
/// da faixa. Sem internet o numero sem cor tambem fica vermelho: ali a cor e
/// aviso de queda, nao velocidade.
func corDaBarra(_ b: Barra, _ f: Faixas) -> NSColor {
    switch b.classe {
    case 0: return b.estilo == .ambos ? .tertiaryLabelColor : .secondaryLabelColor
    case 1: return .systemRed
    default:
        let i = Int(b.classe) - 2
        switch b.estilo {
        case .numeroSemCor: return .labelColor
        case .velocimetro: return corDaFaixa(f, f.indiceTresCores(i))
        default: return corDaFaixa(f, i)
        }
    }
}

/// Poe a barra num botao: o da barra de menus ou um exemplo das configuracoes.
@MainActor
func poeNoBotao(_ botao: NSButton, _ b: Barra, _ f: Faixas) {
    let cor = corDaBarra(b, f)
    if b.estilo.temNumero {
        botao.image = nil
        botao.imagePosition = .noImage
        botao.attributedTitle = tituloBarra(b.estilo, b.txt, cor)
        return
    }
    botao.attributedTitle = NSAttributedString()
    botao.imagePosition = .imageOnly
    if b.estilo == .bolinha {
        botao.image = iconeBolinha(cor, fora: b.classe == 1)
    } else {
        botao.image = iconeVelocimetro(cor, fora: b.classe == 1, ponteiro: b.classe < 2 ? nil : f.ponteiro(Int(b.classe) - 2))
    }
}

/// Um X de braco `s` com os tracos de largura `w`.
private func xis(_ c: NSPoint, _ s: CGFloat, _ w: CGFloat) {
    let p = NSBezierPath()
    p.lineWidth = w
    p.lineCapStyle = .round
    p.move(to: NSPoint(x: c.x - s, y: c.y - s))
    p.line(to: NSPoint(x: c.x + s, y: c.y + s))
    p.move(to: NSPoint(x: c.x - s, y: c.y + s))
    p.line(to: NSPoint(x: c.x + s, y: c.y - s))
    p.stroke()
}

/// Desenha com `cor` numa camada propria, para dar para recortar (modo
/// .clear) sem furar o fundo. O AppKit chama o desenho de novo quando o tema
/// da barra muda, e a cor da faixa escolhe a do tema nessa hora.
private func icone(_ w: CGFloat, _ h: CGFloat, _ cor: NSColor, _ desenha: @escaping (CGContext) -> Void) -> NSImage {
    IconeBarra(size: NSSize(width: w, height: h), flipped: false) { _ in
        guard let cg = NSGraphicsContext.current?.cgContext else { return false }
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        cor.set()
        desenha(cg)
        cg.endTransparencyLayer()
        return true
    }
}

/// Bolinha colorida. Sem internet ela cresce e ganha um X vazado, para nao
/// se confundir com o vermelho de "lenta".
func iconeBolinha(_ cor: NSColor, fora: Bool) -> NSImage {
    icone(14, 14, cor) { cg in
        let r: CGFloat = fora ? 6.5 : 4.5
        NSBezierPath(ovalIn: NSRect(x: 7 - r, y: 7 - r, width: r * 2, height: r * 2)).fill()
        if fora {
            cg.setBlendMode(.clear)
            xis(NSPoint(x: 7, y: 7), 2.2, 1.6)
        }
    }
}

/// Velocimetro de meia-lua. `ponteiro` vai de 0 (latencia baixa, a esquerda)
/// a 1 (alta, a direita); nil = medindo, so o eixo. Sem internet, um X no
/// lugar do ponteiro.
func iconeVelocimetro(_ cor: NSColor, fora: Bool, ponteiro: CGFloat?) -> NSImage {
    icone(22, 15, cor) { cg in
        let c = NSPoint(x: 11, y: 3)
        let arco = NSBezierPath()
        arco.lineWidth = 2.5
        arco.lineCapStyle = .round
        arco.appendArc(withCenter: c, radius: 9.5, startAngle: 0, endAngle: 180)
        arco.stroke()
        if fora {
            xis(NSPoint(x: c.x, y: c.y + 1.3), 2.6, 2.1)
            return
        }
        guard let ponteiro else {
            NSBezierPath(ovalIn: NSRect(x: c.x - 2.3, y: c.y - 2.3, width: 4.6, height: 4.6)).fill()
            return
        }
        // gota: redonda no eixo, fina na ponta, que atravessa o arco
        let g = 142 - 104 * ponteiro
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: 2.3, startAngle: g + 90, endAngle: g + 270)
        p.appendArc(withCenter: NSPoint(x: c.x + 10 * cos(g * .pi / 180), y: c.y + 10 * sin(g * .pi / 180)),
                    radius: 0.8, startAngle: g - 90, endAngle: g + 90)
        p.close()
        // folga em volta do ponteiro, para ele nao se misturar com o arco
        cg.setBlendMode(.clear)
        p.lineWidth = 3
        p.stroke()
        cg.setBlendMode(.normal)
        p.fill()
    }
}
