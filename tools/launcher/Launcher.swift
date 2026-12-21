// Senku Launcher: one button per developer task, with the output underneath.
// Built by tools/launcher/build.sh, which bakes in the repository path.
import AppKit
import SwiftUI
import UserNotifications

struct Job: Identifiable {
  let id: String
  let symbol: String
  let command: String
}

// Commands run with zsh from the repository root.
let tasks: [Job] = [
  Job(id: "Install on iPhone", symbol: "iphone.and.arrow.forward", command: "sh Senku/install_phone.sh"),
  Job(id: "Build IPAs", symbol: "shippingbox", command: "sh Senku/make_ipas.sh"),
]

let repo = Bundle.main.object(forInfoDictionaryKey: "SenkuRepo") as? String ?? FileManager.default.currentDirectoryPath

@MainActor
final class Runner: ObservableObject {
  @Published var output = ""
  @Published var running: Job?
  @Published var status: (String, Bool)?  // (text, succeeded)
  private var process: Process?
  private var started = Date()

  func run(_ task: Job) {
    guard running == nil else { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-lc", task.command]
    p.currentDirectoryURL = URL(fileURLWithPath: repo)
    // Apps opened from Finder get no locale; scripts expect UTF-8.
    p.environment = ProcessInfo.processInfo.environment.merging(["LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]) { $1 }
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    pipe.fileHandleForReading.readabilityHandler = { h in
      let data = h.availableData
      guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
      onMain { self.output += s }
    }
    p.terminationHandler = { proc in
      let ok = proc.terminationStatus == 0
      onMain {
        pipe.fileHandleForReading.readabilityHandler = nil
        let secs = Int(Date().timeIntervalSince(self.started))
        let name = self.running?.id ?? ""
        self.status = (ok ? "\(name) done in \(secs)s" : "\(name) failed (\(proc.terminationStatus))", ok)
        self.running = nil
        self.process = nil
        NSApp.requestUserAttention(.informationalRequest)
        Notifier.post(title: ok ? "✅ \(name) done" : "❌ \(name) failed",
                      body: ok ? "Took \(secs)s." : Notifier.reason(in: self.output))
      }
    }
    output = "$ \(task.command)\n"
    status = nil
    started = Date()
    running = task
    process = p
    do { try p.run() } catch {
      output += "\(error)\n"
      running = nil
    }
  }

  func stop() { process?.terminate() }
}

// Posts a banner when a task ends, even while the launcher is in front.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notifier()

  static func setUp() {
    let c = UNUserNotificationCenter.current()
    c.delegate = shared
    c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  static func post(title: String, body: String) {
    let n = UNMutableNotificationContent()
    n.title = title
    n.body = body
    n.sound = .default
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: nil))
  }

  /// The first error in the output, without the file path in front; else its last line.
  static func reason(in output: String) -> String {
    let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    if let e = lines.first(where: { $0.contains("error:") }) {
      var text = String(e[e.range(of: "error:")!.upperBound...]).trimmingCharacters(in: .whitespaces)
      if let r = text.range(of: " (in target") { text = String(text[..<r.lowerBound]) }
      return text
    }
    return lines.last(where: { !$0.isEmpty }) ?? "See the output for details."
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
    done([.banner, .sound])
  }
}

func onMain(_ body: @escaping @MainActor () -> Void) {
  DispatchQueue.main.async { MainActor.assumeIsolated(body) }
}

struct ContentView: View {
  @StateObject var runner = Runner()

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
        ForEach(tasks) { t in
          Button { runner.run(t) } label: {
            Label(t.id, systemImage: t.symbol).frame(maxWidth: .infinity, minHeight: 28)
          }
          .controlSize(.large)
          .disabled(runner.running != nil)
        }
      }
      HStack {
        if let r = runner.running {
          ProgressView().controlSize(.small)
          Text("\(r.id)…")
          Spacer()
          Button("Stop", role: .destructive) { runner.stop() }
        } else if let (text, ok) = runner.status {
          Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
            .foregroundStyle(ok ? .green : .red)
          Text(text)
          Spacer()
        } else {
          Text("Ready").foregroundStyle(.secondary)
          Spacer()
        }
      }
      .frame(height: 22)
      ScrollViewReader { proxy in
        ScrollView {
          Text(runner.output)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
          Color.clear.frame(height: 1).id("end")
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onChange(of: runner.output) { proxy.scrollTo("end") }
      }
    }
    .padding()
    .frame(minWidth: 520, minHeight: 420)
  }
}

@main
struct LauncherApp: App {
  init() { Notifier.setUp() }

  var body: some Scene {
    WindowGroup("Senku") { ContentView() }
      .windowResizability(.contentMinSize)
  }
}
