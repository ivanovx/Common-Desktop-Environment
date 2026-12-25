// Running an action from its name and arguments to its end (DtActionInvoke:
// DtSvc Action.c, ActionInvP.c, ActionCb.c).

import DtSvcCore
import Foundation
import ToolTalkCore

/// What the user sees of an action. `ActionDialogs` in MotifDtSvc shows
/// windows. Called where the invoker delivers; each completion runs once,
/// there too.
public protocol ActionInterface: AnyObject {
    /// Nil when the user gives up.
    func ask(_ questions: [ActionQuestion], action: String, summary: String?, completion: @escaping ([String]?) -> Void)
    /// The action takes fewer arguments than it was given.
    func confirmExtraArguments(_ count: Int, action: String, completion: @escaping (Bool) -> Void)
    func report(_ error: String, action: String)
}

public struct ActionResult: Equatable, Sendable {
    /// Commands started and messages sent.
    public var started = 0
    public var errors: [ActionError] = []
    public var isCanceled = false
    /// Buffers that the action changed, by the place of the argument.
    public var buffers: [Int: [UInt8]] = [:]
    /// Of the last command that failed, else 0.
    public var exitStatus: Int32 = 0

    public init() {}
}

/// Everything here runs where `deliver` puts it, which has to be one thread:
/// the main queue, or the mailbox of an X11 event loop.
public final class ActionInvoker: @unchecked Sendable {
    public struct Options {
        /// Added after TERM_OPTS.
        public var terminalOptions: [String] = []
        /// For relative names, and for commands that say no other.
        public var directory = FileManager.default.currentDirectoryPath
        /// Where commands run, instead of their EXEC_HOST.
        public var host: String?
        public init() {}
    }

    public typealias Delivery = (@escaping () -> Void) -> Void

    public var database: DesktopDatabase
    public var launcher: CommandLauncher
    public weak var interface: ActionInterface?
    private let hosts: ActionHosts
    private let messages: MessageSender
    private let log: MessageLog
    private let deliver: Delivery

    public init(database: DesktopDatabase, environment: Environment = ProcessInfo.processInfo.environment,
                interface: ActionInterface? = nil, messages: MessageSender = .shared, log: MessageLog = .shared,
                deliver: @escaping Delivery = { DispatchQueue.main.async(execute: $0) }) {
        self.database = database
        self.interface = interface
        self.messages = messages
        self.log = log
        self.deliver = deliver
        launcher = CommandLauncher(environment: environment)
        hosts = ActionHosts(environment: environment)
    }

    /// Runs the action. `invoked` is called when all its commands have
    /// started, `completion` when they have ended. The program has to stay
    /// until then if there are buffers.
    public func invoke(_ name: String, _ objects: [ActionObject] = [], options: Options = Options(),
                       invoked: ((ActionResult) -> Void)? = nil, completion: ((ActionResult) -> Void)? = nil) {
        let typed = objects.map { database.type($0, directory: options.directory) }
        Invocation(self, name, typed, options, invoked, completion).start()
    }

    fileprivate final class Invocation {
        private let invoker: ActionInvoker
        private let name: String
        private let options: Options
        private let invoked: ((ActionResult) -> Void)?
        private let completion: ((ActionResult) -> Void)?
        /// The objects still to be run, with their places.
        private var remaining: [(Int, TypedObject)]
        private var result = ActionResult()
        private var running = 0
        private var isInvoked = false

        init(_ invoker: ActionInvoker, _ name: String, _ objects: [TypedObject], _ options: Options,
             _ invoked: ((ActionResult) -> Void)?, _ completion: ((ActionResult) -> Void)?) {
            self.invoker = invoker
            self.name = name
            self.options = options
            self.invoked = invoked
            self.completion = completion
            remaining = Array(objects.enumerated()).map { ($0.offset, $0.element) }
        }

        func start() {
            let objects = remaining
            remaining = []
            run(objects)
        }

        /// The next of the objects that did not fit, each on its own: its
        /// type can lead to another action.
        private func next() {
            guard !result.isCanceled, !remaining.isEmpty else {
                isInvoked = true
                invoked?(result)
                finishIfDone()
                return
            }
            run([remaining.removeFirst()])
        }

        private func finishIfDone() {
            guard isInvoked, running == 0 else { return }
            completion?(result)
        }

        private func fail(_ error: ActionError, label: String? = nil) {
            result.errors.append(error)
            invoker.log.log(.error, "\(name): \(error)")
            invoker.interface?.report(error.description, action: label ?? invoker.database.label(of: name) ?? name)
        }

        private func cancel() {
            result.isCanceled = true
            next()
        }

        private func run(_ objects: [(Int, TypedObject)]) {
            let resolved: ResolvedAction
            do { resolved = try invoker.database.resolve(name, objects: objects.map(\.1)) } catch {
                fail(error as? ActionError ?? .message("\(error)"))
                return next()
            }
            let action = resolved.action, unused = action.unusedArguments(of: objects.count)
            if unused > 0, action.arity == .multiple {
                guard let interface = invoker.interface else { return ask(resolved, objects) }
                interface.confirmExtraArguments(unused, action: resolved.label) { [self] goOn in
                    if goOn { ask(resolved, objects) } else { cancel() }
                }
            } else if unused > 0 {
                remaining = objects.dropFirst() + remaining
                ask(resolved, [objects[0]])
            } else {
                ask(resolved, objects)
            }
        }

        private func ask(_ resolved: ResolvedAction, _ objects: [(Int, TypedObject)]) {
            let questions = resolved.action.questions(for: objects.count)
            guard !questions.isEmpty, let interface = invoker.interface else { return perform(resolved, objects, [], []) }
            interface.ask(questions, action: resolved.label, summary: resolved.action.summary) { [self] answers in
                guard let answers else { return cancel() }
                perform(resolved, objects, questions, answers)
            }
        }

        private func perform(_ resolved: ResolvedAction, _ objects: [(Int, TypedObject)],
                             _ questions: [ActionQuestion], _ answers: [String]) {
            // Answers for Arg_n go to their places, the others stay in order.
            var arguments: [TypedObject?] = objects.map(\.1), texts: [String] = []
            for (question, answer) in zip(questions, answers) {
                guard let n = question.argument else { texts.append(answer); continue }
                guard !answer.isEmpty else { continue }
                while arguments.count < n { arguments.append(nil) }
                var object = invoker.database.type(.file(answer), directory: options.directory)
                object.isRawText = !question.isFile
                arguments[n - 1] = object
            }

            var files: [(Int, BufferFile)] = []
            do {
                if resolved.action.type == .command {
                    for (index, object) in arguments.enumerated() {
                        guard let object, case .buffer(let buffer) = object.object else { continue }
                        let file = try BufferFile(buffer, type: object.type, dataTypes: invoker.database.dataTypes,
                                                  environment: invoker.launcher.environment)
                        files.append((objects[index].0, file))
                        arguments[index]?.path = file.path
                        if object.name.isEmpty { arguments[index]?.name = file.path }
                    }
                }
                let planner = ActionPlanner(dataTypes: invoker.database.dataTypes, hosts: invoker.hosts)
                let plan = planner.plan(resolved, objects: arguments, answers: texts, directory: options.directory,
                                        terminalOptions: options.terminalOptions)
                switch plan {
                case .command(var command):
                    if let host = options.host { command.hosts = [host] }
                    try launch(command, files)
                case .message(let message): send(message, label: resolved.label, places: objects.map(\.0))
                case nil: break
                }
                result.started += 1
            } catch {
                files.forEach { $0.1.remove() }
                fail(error as? ActionError ?? .message("\(error)"), label: resolved.label)
            }
            next()
        }

        private func launch(_ plan: CommandPlan, _ files: [(Int, BufferFile)]) throws {
            let pid = try invoker.launcher.launch(plan, log: invoker.log)
            running += 1
            let deliver = invoker.deliver, ended = Ended(self, files)
            ChildProcess.onExit(of: pid) { status in
                deliver { ended.invocation.commandEnded(status, ended.files) }
            }
        }

        private func commandEnded(_ status: Int32, _ files: [(Int, BufferFile)]) {
            if status != 0 { result.exitStatus = status }
            for (place, file) in files {
                if let bytes = file.result() { result.buffers[place] = bytes }
                file.remove()
            }
            running -= 1
            finishIfDone()
        }

        private func send(_ plan: MessagePlan, label: String, places: [Int]) {
            running += 1
            invoker.messages.send(plan) { [self] answer in
                invoker.deliver { [self] in
                    switch answer {
                    case .failure(let error): fail(error, label: label)
                    case .success(let reply):
                        if let failure = reply.failure, !reply.isCanceled { fail(.message(failure), label: label) }
                        if reply.isCanceled { result.isCanceled = true }
                        for (index, bytes) in reply.values {
                            guard plan.arguments.indices.contains(index), let source = plan.arguments[index].source,
                                  places.indices.contains(source - 1) else { continue }
                            result.buffers[places[source - 1]] = bytes
                        }
                    }
                    running -= 1
                    finishIfDone()
                }
            }
        }
    }

    /// Carries the invocation through the thread that waits for the child.
    private final class Ended: @unchecked Sendable {
        let invocation: Invocation
        let files: [(Int, BufferFile)]
        init(_ invocation: Invocation, _ files: [(Int, BufferFile)]) {
            self.invocation = invocation
            self.files = files
        }
    }
}
