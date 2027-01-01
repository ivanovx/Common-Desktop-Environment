import Foundation

guard let options = Options.parse() else { exit(2) }
guard let app = PanelApp(options: options) else { exit(1) }
app.run()
