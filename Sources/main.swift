// Mac Netwatcher - a conexao com a internet na barra de menus do macOS, em
// Swift + AppKit.
//
// Um NSStatusItem mostra a latencia e, ao clicar, um menu com o painel
// desenhado a mao (sem WebView, sem HTML). Testa a conexao por TCP, entao
// funciona em redes que bloqueiam ping.
//
// Pensado para gastar o minimo de bateria: a fila da sonda registra as
// amostras sozinha e so acorda a thread principal quando o texto da barra
// precisa mudar ou quando o menu esta aberto. O painel so e desenhado com o
// menu aberto.

import AppKit

let NOME_APP = "Mac Netwatcher"
let SITE = "https://github.com/seupedro/mac-netwatcher"

@MainActor
enum App {
    static var comum: Comum!
    static var sonda: Sonda!
    static var item: NSStatusItem!
    static var menu: NSMenu!
    static var painel: Painel!
    static var barraAplicada: UInt64 = 0
    static let fundoDeTeste = getenv("NETWATCH_PNG") != nil
    static var sinais: [DispatchSourceSignal] = []
    /// itens do menu da barra que tem texto, na ordem de traduzMenus
    static var itensComTexto: [NSMenuItem] = []
    static var observadores: [NSObjectProtocol] = []

    /// Poe no botao da barra de menus o que barraMudou decidiu, se ainda nao
    /// esta la. Mexe no botao fora da trava: o AppKit pode perguntar a
    /// descricao da imagem no meio, e ela usa a trava.
    static func aplicaBarra() {
        let (b, f) = comum.com { ($0.barra, $0.m.faixas) }
        if barraAplicada == b.versao { return }
        barraAplicada = b.versao
        if let botao = item.button { poeNoBotao(botao, b, f) }
    }

    /// Decide de novo o que a barra mostra e aplica.
    static func atualizaBarra() {
        comum.com { _ = barraMudou($0) }
        aplicaBarra()
    }

    /// A latencia de agora, para a dica do botao e o VoiceOver.
    static func descricao() -> String { comum.com { descricaoBarra($0.m, agora()) } }

    /// Roda na thread principal quando a fila da sonda pede.
    static func acordou(png: Bool, teste: Bool) {
        aplicaBarra()
        if comum.com({ $0.menuAberto }) { painel.needsDisplay = true }
        if png, let d = getenv("NETWATCH_PNG") {
            let destino = String(cString: d)
            // NETWATCH_PNG_AJUSTES=1|salvar|trocar: a imagem e da janela de configuracoes
            if let a = getenv("NETWATCH_PNG_AJUSTES") {
                Ajustes.salvaPng(destino, modo: String(cString: a)) { encerrar() }
            } else {
                salvaPng(painel, destino)
                encerrar()
            }
        }
        if teste { testeDeMemoria() }
    }

    /// Para testes: NETWATCH_TESTE_MENU=s abre o menu por s segundos e
    /// NETWATCH_TESTE_AJUSTES=s abre a janela de configuracoes e clica no
    /// primeiro poco de cor (abre o painel de cores) por s segundos, para medir a memoria depois (o app continua).
    static func testeDeMemoria() {
        if let s = getenv("NETWATCH_TESTE_AJUSTES").flatMap({ Double(String(cString: $0)) }) {
            Ajustes.abrir()
            Ajustes.aberta?.clicaPrimeiroPoco()
            DispatchQueue.main.asyncAfter(deadline: .now() + s) { Ajustes.aberta?.janela.close() }
        }
        if let s = getenv("NETWATCH_TESTE_MENU").flatMap({ Double(String(cString: $0)) }) {
            // o fechamento tem que rodar durante o laco do menu, que bloqueia aqui
            let t = Timer(timeInterval: s, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTracking() } }
            RunLoop.main.add(t, forMode: .common)
            item.button?.performClick(nil)
        }
    }

    /// Para testes: com NETWATCH_PNG=arquivo.png, desenha o painel fora da
    /// tela depois de 4 amostras, grava a imagem e sai.
    static func salvaPng(_ v: NSView, _ destino: String) {
        let b = v.bounds
        guard let rep = v.bitmapImageRepForCachingDisplay(in: b) else { return }
        v.cacheDisplay(in: b, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: destino))
    }

    /// Linha com hora no ~/Library/Logs/Netwatch.log (stderr do LaunchAgent).
    nonisolated static func log(_ msg: String) {
        fputs("\(fmt(agora(), "%Y-%m-%d %H:%M:%S")) \(msg)\n", stderr)
    }

    static func encerrar() -> Never {
        comum?.com { $0.m.encerra() }
        exit(0)
    }

    /// Menu fechado: o painel nao vai ser desenhado tao cedo.
    static func menuFechou() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { devolveMemoria() }
    }

    /// Devolve ao sistema as paginas que o malloc guardou livres depois de
    /// desenhar o painel ou fechar a janela de configuracoes. Sem isso, o
    /// pico de uso fica contado no footprint para sempre (fragmentacao).
    static func devolveMemoria() {
        malloc_zone_pressure_relief(nil, 0)
    }

    static func itemMenu(_ acao: Selector, _ tecla: String) -> NSMenuItem {
        let it = NSMenuItem(title: "", action: acao, keyEquivalent: tecla)
        it.target = Acoes.shared
        itensComTexto.append(it)
        return it
    }

    /// Poe os textos do menu da barra e do menu principal no idioma em uso.
    static func traduzMenus() {
        let titulos = [
            tr("Abrir histórico de quedas", "Open outage history"),
            tr("Mostrar logs no Finder", "Show logs in Finder"),
            tr("Configurações…", "Settings…"),
            tr("Sair do \(NOME_APP)", "Quit \(NOME_APP)"),
        ]
        for (it, t) in zip(itensComTexto, titulos) { it.title = t }
        NSApp.mainMenu = menuPrincipal()
    }

    /// O idioma mudou (janela de configuracoes ou config.toml editado): troca
    /// os textos de tudo que ja esta na tela.
    static func idiomaMudou() {
        traduzMenus()
        comum.com { $0.barra.classe = .max }  // "sem rede" / "offline"
        atualizaBarra()
        painel.needsDisplay = true
        Ajustes.aberta?.traduz()
    }

    /// Menu principal invisivel (app de barra de menus nao mostra), so para os
    /// atalhos de edicao (⌘C, ⌘V, ⌘A...) e ⌘W funcionarem na janela de
    /// configuracoes. Os itens vao para quem estiver em foco (alvo nulo).
    static func menuPrincipal() -> NSMenu {
        func sub(_ titulo: String, _ itens: [(String, Selector, String)]) -> NSMenuItem {
            let m = NSMenu(title: titulo)
            for (t, a, k) in itens { m.addItem(NSMenuItem(title: t, action: a, keyEquivalent: k)) }
            let it = NSMenuItem()
            it.submenu = m
            return it
        }
        let principal = NSMenu()
        principal.addItem(sub(NOME_APP, [(tr("Fechar janela", "Close Window"), #selector(NSWindow.performClose(_:)), "w")]))
        principal.addItem(sub(tr("Editar", "Edit"), [
            (tr("Desfazer", "Undo"), Selector(("undo:")), "z"),
            (tr("Refazer", "Redo"), Selector(("redo:")), "Z"),
            (tr("Recortar", "Cut"), #selector(NSText.cut(_:)), "x"),
            (tr("Copiar", "Copy"), #selector(NSText.copy(_:)), "c"),
            (tr("Colar", "Paste"), #selector(NSText.paste(_:)), "v"),
            (tr("Selecionar tudo", "Select All"), #selector(NSText.selectAll(_:)), "a"),
        ]))
        return principal
    }

    /// Aberto pelo Finder/Launchpad com o LaunchAgent instalado: pede ao
    /// launchd para subir o servico e sai, em vez de rodar uma copia fora dele.
    static func redirecionaParaLaunchd(_ rotulo: String) {
        // com outra pasta de logs (testes) roda solto, sem mexer no servico
        let peloLaunchd = getenv("XPC_SERVICE_NAME").map { String(cString: $0) == rotulo } ?? false
        guard !peloLaunchd, getenv("NETWATCH_DIR") == nil, let h = getenv("HOME") else { return }
        let plist = String(cString: h) + "/Library/LaunchAgents/\(rotulo).plist"
        guard existe(plist) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["kickstart", "gui/\(getuid())/\(rotulo)"]
        if (try? p.run()) != nil {
            p.waitUntilExit()
            if p.terminationStatus == 0 { exit(0) }
        }
    }

    static func inicia() {
        let rotulo = Bundle.main.bundleIdentifier ?? "xyz.paralaxe.netwatch"
        redirecionaParaLaunchd(rotulo)

        guard var cfg = Config.padrao() else {
            fputs("netwatch: HOME nao definido\n", stderr)
            exit(2)
        }
        if let e = cfg.resolveAlvos() {
            fputs("netwatch: \(e)\n", stderr)
            exit(2)
        }
        criaPastas(cfg.dir)
        // uma instancia so: duas gravando duplicariam as amostras do samples.csv
        let trava = open(juntar(cfg.dir, "netwatch.lock"), O_CREAT | O_WRONLY, 0o644)
        if trava < 0 || flock(trava, LOCK_EX | LOCK_NB) != 0 {
            fputs("netwatch: ja tem outro aberto\n", stderr)
            exit(0)
        }
        guard let m = Monitor(cfg) else {
            fputs("netwatch: nao deu para abrir \(cfg.dir)\n", stderr)
            exit(1)
        }
        if let j = getenv("NETWATCH_JANELA").flatMap({ Int(String(cString: $0)) }) {
            m.janela = min(max(j, 0), JANELAS.count - 1)  // para testes, junto com NETWATCH_PNG
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if let t = getenv("NETWATCH_TEMA") {
            // para testes, junto com NETWATCH_PNG: "claro" ou "escuro"
            app.appearance = NSAppearance(named: String(cString: t) == "escuro" ? .darkAqua : .aqua)
        }

        let comum = Comum(m)
        self.comum = comum
        painel = Painel(janela: m.janela)
        menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = painel
        let it = NSMenuItem()
        it.view = painel
        menu.addItem(it)
        menu.addItem(.separator())
        menu.addItem(itemMenu(#selector(Acoes.abrirHistorico(_:)), ""))
        menu.addItem(itemMenu(#selector(Acoes.mostrarPasta(_:)), ""))
        menu.addItem(itemMenu(#selector(Acoes.abrirAjustes(_:)), ","))
        menu.addItem(.separator())
        menu.addItem(itemMenu(#selector(Acoes.sair(_:)), "q"))
        traduzMenus()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        // Dica sob demanda: um toolTip fixo teria que ser trocado a cada
        // amostra. A area passa do botao de proposito, porque a largura dele
        // muda com o texto.
        item.button?.addToolTip(NSRect(x: 0, y: 0, width: 400, height: 100), owner: Acoes.shared, userData: nil)

        let central = NSWorkspace.shared.notificationCenter
        observadores.append(central.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            log("mac indo dormir: medicao parada")
            MainActor.assumeIsolated { sonda.pausa() }
        })
        // Acordou de verdade (DidWake) ou a tela ligou (ScreensDidWake, que
        // tambem cobre um sono cancelado). Acordar de manutencao nao manda
        // nenhum dos dois, entao a medicao continua parada nele.
        for nome in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observadores.append(central.addObserver(forName: nome, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard sonda.estaParado else { return }
                    log("mac acordou: medicao retomada")
                    comum.com { $0.m.medindo = true }
                    atualizaBarra()
                    sonda.retoma()
                }
            })
        }
        // Tela apagada com o Mac acordado (download, musica): a medicao segue,
        // mas a barra para de ser redesenhada ate a tela acender.
        observadores.append(central.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { comum.com { $0.telaApagada = true } }
        })
        observadores.append(central.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                comum.com { $0.telaApagada = false }
                atualizaBarra()
            }
        })
        atualizaBarra()

        let querPng = fundoDeTeste
        let querTeste = getenv("NETWATCH_TESTE_MENU") != nil || getenv("NETWATCH_TESTE_AJUSTES") != nil
        let modo: Sonda.Modo = getenv("NETWATCH_SONDA").map { String(cString: $0) } == "fio" ? .fio : .gcd
        sonda = Sonda(alvos: cfg.alvos, intervalo: cfg.intervalo, timeout: cfg.timeout, modo: modo) { a, alvo in
            let (acorda, png, teste) = comum.com { c -> (Bool, Bool, Bool) in
                c.m.registra(a, alvo: alvo)
                c.amostras += 1
                let aberto = c.menuAberto
                let png = querPng && c.amostras == 4
                let teste = querTeste && c.amostras == 3
                let barra = !c.telaApagada && barraMudou(c)
                return (barra || aberto || png || teste, png, teste)
            }
            if acorda {
                DispatchQueue.main.async { MainActor.assumeIsolated { acordou(png: png, teste: teste) } }
            }
        }
        sonda.inicia()

        // SIGTERM (launchctl stop, logout), SIGINT e SIGHUP: grava o FIM antes
        // de sair. Pelo GCD, sem thread esperando sinal.
        for s: Int32 in [SIGTERM, SIGINT, SIGHUP] {
            signal(s, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: s, queue: .main)
            src.setEventHandler { MainActor.assumeIsolated { () -> Void in encerrar() } }
            src.activate()
            sinais.append(src)
        }
    }
}

/// Alvo dos itens do menu e dono da dica do botao da barra.
@MainActor
final class Acoes: NSObject, NSViewToolTipOwner {
    static let shared = Acoes()

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String { App.descricao() }

    private func caminho(_ nome: String) -> URL {
        URL(fileURLWithPath: juntar(App.comum.com { $0.m.cfg.dir }, nome))
    }

    @objc func abrirHistorico(_ sender: Any?) { NSWorkspace.shared.open(caminho("events.log")) }

    @objc func mostrarPasta(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([caminho("samples.csv")]) }

    @objc func abrirAjustes(_ sender: Any?) { Ajustes.abrir() }

    @objc func sair(_ sender: Any?) { App.encerrar() }
}

MainActor.assumeIsolated { App.inicia() }
NSApplication.shared.run()
