// Estado dividido entre a fila da sonda e a thread principal, e a decisao do
// que a barra mostra.

import Darwin
import os

/// O que a barra deve mostrar. `versao` sobe a cada troca, para a thread
/// principal saber se ja aplicou.
struct Barra {
    var classe: UInt8 = .max
    /// vazio nos estilos sem numero (so a bolinha e velocimetro)
    var txt = ""
    var estilo: EstiloBarra = .ambos
    var versao: UInt64 = 0
}

/// Tudo que as duas threads leem e escrevem, atras de uma trava so.
final class Comum: @unchecked Sendable {
    let m: Monitor
    var barra = Barra()
    var menuAberto = false
    /// tela apagada com o Mac acordado: ninguem ve a barra, nao redesenha
    var telaApagada = false
    var amostras = 0
    private let trava = OSAllocatedUnfairLock()

    init(_ m: Monitor) { self.m = m }

    func com<R>(_ f: (Comum) -> R) -> R {
        trava.lock()
        defer { trava.unlock() }
        return f(self)
    }
}

/// Classe da barra (2 + indice da faixa) com histerese: para trocar de cor a
/// latencia tem que passar 15% alem do limite da faixa atual. Sem isso, uma
/// conexao oscilando perto de 100 ms trocava de cor ~10 vezes por minuto.
func classeMs(_ f: Faixas, _ ms: Float, _ atual: UInt8) -> UInt8 {
    let bruta = f.indice(ms)
    let c = Int(atual) - 2
    guard atual != .max, c >= 0, c < f.lista.count else { return UInt8(2 + bruta) }
    let sobe = bruta > c && (f.lista[c].ateMs.map { ms > $0 * 1.15 } ?? false)
    let desce = bruta < c && (f.lista[c - 1].ateMs.map { ms < $0 * 0.85 } ?? false)
    return UInt8(2 + (sobe || desce ? bruta : c))
}

/// O numero vai colado na bolinha. Com um algarismo so, um espaco de
/// algarismo no fim guarda o lugar do segundo: oscilar entre 9 e 10 ms nao
/// empurra os icones vizinhos.
func textoMs(_ ms: Float) -> String {
    let n = String(Int(ms.rounded()))
    return n + " ms" + (n.count < 2 ? "\u{2007}" : "")
}

/// Decide o que a barra mostra; devolve true se mudou. A barra segue a
/// ultima amostra (a cada 2 s), com o menu aberto ou fechado. Cada troca
/// redesenha o botao (Core Animation + Metal, com threads do sistema), entao
/// so muda se o texto ou a cor mudou (nos estilos sem numero, so a cor).
func barraMudou(_ c: Comum) -> Bool {
    let m = c.m
    let b = c.barra
    var classe: UInt8 = 0
    var txt = "…"
    if !m.medindo && !m.online {
        classe = 1
        txt = tr("sem rede", "offline")
    } else if !m.medindo, let u = m.ultimo {
        classe = classeMs(m.faixas, u.ms, b.classe)
        txt = textoMs(u.ms)
    }
    if !m.estilo.temNumero { txt = "" }
    if classe == b.classe && txt == b.txt && m.estilo == b.estilo { return false }
    c.barra = Barra(classe: classe, txt: txt, estilo: m.estilo, versao: b.versao + 1)
    return true
}

/// Frase da dica do botao e do VoiceOver: a latencia de agora em qualquer
/// estilo, inclusive nos que nao mostram o numero. So e montada quando alguem
/// pergunta (mouse parado no icone, leitor de tela).
func descricaoBarra(_ m: Monitor, _ agora: Double) -> String {
    if m.medindo { return tr("Medindo…", "Measuring…") }
    if !m.online {
        let ha = dur(agora - m.caiuEm)
        return tr("Sem internet há \(ha)", "No internet for \(ha)")
    }
    guard let u = m.ultimo else { return tr("Medindo…", "Measuring…") }
    let ms = Int(u.ms.rounded())
    return tr("Latência: \(ms) ms", "Latency: \(ms) ms")
}
