import Cocoa

// 纯原生入口，无 Flutter 依赖
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

// 最小菜单栏，确保应用获得前台激活
let mainMenu = NSMenu()
let appMenuItem = NSMenuItem()
mainMenu.addItem(appMenuItem)
let appMenu = NSMenu()
appMenu.addItem(withTitle: L("menu.about"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
appMenu.addItem(.separator())
appMenu.addItem(withTitle: L("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
appMenuItem.submenu = appMenu
app.mainMenu = mainMenu

app.activate(ignoringOtherApps: true)
app.run()
