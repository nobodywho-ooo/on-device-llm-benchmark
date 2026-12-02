import Cocoa
import FlutterMacOS
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.minSize = NSSize(width: 1000, height: 700)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Secondary windows (the Scores window) get their own Flutter engine:
    // register plugins there too, and give them a usable size and title.
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
      if let window = controller.view.window {
        window.title = "Intelligence Score"
        window.setContentSize(NSSize(width: 1200, height: 900))
        window.minSize = NSSize(width: 700, height: 500)
        window.center()
      }
    }

    super.awakeFromNib()
  }
}
