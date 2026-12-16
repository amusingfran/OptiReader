import AppKit
import ReaderPDF

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(); main.addItem(item)
            let m = NSMenu(title: title); item.submenu = m
            items.forEach(m.addItem)
        }
        func mi(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            return i
        }
        func toneMenuItem() -> NSMenuItem {
            let item = NSMenuItem(title: L("cmd.pageTone"), action: nil, keyEquivalent: "")
            let sub = NSMenu(title: L("cmd.pageTone"))
            for (i, name) in [L("tone.normal"), L("tone.sepia"), L("tone.dark")].enumerated() {
                let t = NSMenuItem(title: name, action: #selector(AppDelegate.setPageTone(_:)), keyEquivalent: "")
                t.tag = i; sub.addItem(t)
            }
            item.submenu = sub
            return item
        }
        add(Loc.appName, [mi(L("menu.about", Loc.appName), #selector(AppDelegate.showAbout(_:))), .separator(),
                          mi(L("menu.quit", Loc.appName), #selector(NSApplication.terminate(_:)), "q")])
        add(L("menu.file"), [
            mi(L("cmd.library"), #selector(AppDelegate.showLibrary(_:)), "b", [.command, .shift]),
            mi(L("cmd.open"), #selector(AppDelegate.openDocument(_:)), "o"),
            mi(L("cmd.newTab"), #selector(AppDelegate.newTab(_:)), "t"),
            mi(L("cmd.reopenTab"), #selector(ReaderWindowController.reopenClosedTab(_:)), "t", [.command, .shift]),
            mi(L("cmd.newWindow"), #selector(AppDelegate.newWindowForCurrentDocument(_:)), "n"),
            mi(L("cmd.closeTab"), #selector(ReaderWindowController.closeTab(_:)), "w"),
            mi(L("cmd.closeWindow"), #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ])
        add(L("menu.edit"), [
            mi(L("cmd.find"), #selector(ReaderWindowController.focusSearch(_:)), "f"),
            mi(L("cmd.findNext"), #selector(ReaderWindowController.findNext(_:)), "g"),
            mi(L("cmd.findPrevious"), #selector(ReaderWindowController.findPrevious(_:)), "g", [.command, .shift]),
            mi(L("cmd.copy"), #selector(NSText.copy(_:)), "c"),
            mi(L("cmd.undo"), Selector(("undo:")), "z"),
            mi(L("cmd.redo"), Selector(("redo:")), "z", [.command, .shift]),
        ])
        add(L("menu.view"), [
            mi(L("cmd.zoomIn"), #selector(ReaderWindowController.zoomIn(_:)), "+"),
            mi(L("cmd.zoomOut"), #selector(ReaderWindowController.zoomOut(_:)), "-"),
            mi(L("cmd.darkPages"), #selector(AppDelegate.toggleDarkPages(_:)), "d", [.command, .shift]),
            toneMenuItem(),
            mi(L("cmd.cropMargins"), #selector(ReaderWindowController.toggleAutoCrop(_:)), "m", [.command, .shift]),
            mi(L("cmd.readingGuide"), #selector(ReaderWindowController.toggleGuide(_:)), "r", [.command, .shift]),
            mi(L("cmd.snapshot"), #selector(ReaderWindowController.startSnapshot(_:)), "k", [.command, .shift]),
            mi(L("cmd.actualSize"), #selector(ReaderWindowController.zoomActual(_:)), "0"),
            mi(L("cmd.fitWidth"), #selector(ReaderWindowController.zoomFit(_:)), "9", [.command, .option]),
            mi(L("cmd.fitColumn"), #selector(ReaderWindowController.fitColumn(_:)), "8", [.command, .option]),
            mi(L("cmd.readerMode"), #selector(ReaderWindowController.toggleReaderMode(_:)), "r", [.command, .option]),
            mi(L("cmd.reflow"), #selector(ReaderWindowController.toggleReflow(_:)), "t", [.command, .option]),
            mi(L("cmd.rightPanel"), #selector(ReaderWindowController.toggleRightPanel(_:)), "0", [.command, .option]),
            mi(L("cmd.ocr"), #selector(AppDelegate.toggleOCR(_:)), "", .command),
            .separator(),
            mi(L("cmd.splitView"), #selector(ReaderWindowController.toggleSplit(_:)), "d", [.command, .option]),
            mi(L("cmd.unsplit"), #selector(ReaderWindowController.unsplit(_:))),
            mi(L("cmd.openOtherPane"), #selector(ReaderWindowController.openInOtherPane(_:)), "o", [.command, .shift]),
            mi(L("cmd.closePane"), #selector(ReaderWindowController.closePane(_:)), "w", [.command, .option]),
            mi(L("cmd.switchPane"), #selector(ReaderWindowController.switchPane(_:)), "\t", .option),
        ])
        add(L("menu.tabs"), [
            mi(L("cmd.nextTab"), #selector(ReaderWindowController.selectNextTab(_:)), "\t", .control),
            mi(L("cmd.prevTab"), #selector(ReaderWindowController.selectPreviousTab(_:)), "\u{19}", .control),
            mi(L("cmd.closeOtherTabs"), #selector(ReaderWindowController.closeOtherTabs(_:))),
            .separator(),
        ] + (1...9).map { n -> NSMenuItem in
            let i = mi(n == 9 ? L("cmd.lastTab") : L("menu.tabN", n), #selector(ReaderWindowController.selectTabNumber(_:)), String(n))
            i.tag = n; return i
        })
        add(L("menu.annotate"), [
            mi(L("cmd.highlight"), #selector(ReaderWindowController.annotateHighlight(_:)), "h", [.command, .shift]),
            mi(L("cmd.underline"), #selector(ReaderWindowController.annotateUnderline(_:)), "u", [.command, .shift]),
            mi(L("cmd.strike"), #selector(ReaderWindowController.annotateStrike(_:)), "x", [.command, .shift]),
            mi(L("cmd.note"), #selector(ReaderWindowController.annotateNote(_:)), "n", [.command, .shift]),
            mi(L("cmd.palette"), #selector(ReaderWindowController.showAnnotationPalette(_:)), "a", [.command, .shift]),
            mi(L("cmd.exportMd"), #selector(ReaderWindowController.exportMarkdown(_:)), "", .command),
            mi(L("cmd.exportAnnotated"), #selector(ReaderWindowController.exportAnnotated(_:)), "e", [.command, .shift]),
        ])
        add(L("menu.go"), [
            mi(L("cmd.goToPage"), #selector(ReaderWindowController.goToPage(_:)), "l"),
            mi(L("cmd.back"), #selector(ReaderWindowController.goBack(_:)), "[" ),
            mi(L("cmd.forward"), #selector(ReaderWindowController.goForward(_:)), "]"),
            mi(L("cmd.sidebarToggle"), #selector(ReaderWindowController.toggleOutline(_:)), "s", [.command, .option]),
            mi(L("cmd.showThumbnails"), #selector(ReaderWindowController.showThumbnails(_:)), "1", [.command, .option]),
            mi(L("cmd.showAnnotations"), #selector(ReaderWindowController.showAnnotationsList(_:)), "3", [.command, .option]),
            mi(L("cmd.showOutline"), #selector(ReaderWindowController.showOutline(_:)), "2", [.command, .option]),
        ])
        add(L("menu.help"), [mi(L("menu.helpBook", Loc.appName), #selector(AppDelegate.showHelp(_:)), "?", .command),
                           ] + (AppDelegate.tutorialURL == nil ? [] : [mi(L("menu.tutorial", Loc.appName), #selector(AppDelegate.showTutorial(_:)))]))
        NSApp.helpMenu = main.items.last?.submenu
        return main
    }
}
