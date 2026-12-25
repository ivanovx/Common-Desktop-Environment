// The search paths of the desktop (programs/dtsearchpath/dtsp).
//
// The administrator and the user name application servers and directories in
// the DTSPSYS… and DTSPUSER… variables. Out of them come the paths on which
// the desktop looks for applications, actions, icons, help and manuals.

import DtSvcCore
import Foundation

/// `host:/path`. The local host is always "localhost".
struct Place: Hashable {
    static let localHost = "localhost"
    var host: String
    var path: String
    var isLocal: Bool { host == Self.localHost }
}

/// A list as it is written: `host:/path`, `host:`, `/path` or `host`,
/// separated by commas.
struct PlaceList {
    private(set) var places: [Place] = []

    /// A host without a path stands for its `configuration` directory.
    init(_ text: String, configuration: String) {
        var host: String?
        func add(_ place: Place) { if !places.contains(place) { places.append(place) } }
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "," }) {
            let word = part.trimmingCharacters(in: .whitespaces)
            if word.hasPrefix("/") {
                add(Place(host: host ?? Place.localHost, path: word))
                host = nil
            } else {
                // `host:,` and `host,host`: the one before has no path.
                if let host { add(Place(host: host, path: configuration)) }
                host = word.isEmpty ? nil : word
            }
        }
        if let host { add(Place(host: host, path: configuration)) }
    }
}

public struct SearchPathOptions: Equatable {
    public var isVerbose = false
    /// `-u`: shows the paths of this user.
    public var user: String?
    /// `-T`: goes through the mount point without asking ToolTalk.
    public var avoidsToolTalk = false
    /// `-o`: takes directories that do not exist too.
    public var keepsMissing = false
    /// `-a`: cuts the mount point of the automounter.
    public var cutsAutomounter = false
    public var isCShell = false

    public static let usage = "Usage: dtsearchpath [ -v | -T | -o | -a | -csh | -ksh ] [ -u <login-name> ]"

    /// Nil when there is something wrong with the arguments.
    public init?(_ arguments: [String], shell: String?) {
        isCShell = shell?.contains("csh") ?? false
        var rest = arguments[...], isKornShell = false
        while let argument = rest.popFirst() {
            switch argument {
            case "-v": isVerbose = true
            case "-T": avoidsToolTalk = true
            case "-o": keepsMissing = true
            case "-a": cutsAutomounter = true
            case "-csh", "-c": isCShell = true
            case "-ksh": isKornShell = true
            case "-u":
                guard let name = rest.popFirst(), !name.hasPrefix("-") else { return nil }
                user = name
            default: return nil
            }
        }
        if isKornShell { isCShell = false }
    }
}

public struct SearchPaths {
    public struct Variable: Equatable {
        public var name: String
        public var elements: [String]
        public var separator: String
        public var value: String { elements.joined(separator: separator) }
    }

    /// Maps a path on another host to one that works here.
    public typealias RemotePath = (_ host: String, _ path: String) -> String?

    public private(set) var variables: [Variable] = []
    public let mountPoint: String

    private let options: SearchPathOptions
    private let environment: Environment
    private let home: String
    private let remotePath: RemotePath
    private let isDirectory: (String) -> Bool
    private let configuration: String, installation: String, data: String

    /// `home` is the home directory of the user whose paths these are.
    public init(options: SearchPathOptions, environment: Environment, home: String,
                remotePath: @escaping RemotePath = { _, _ in nil }, isDirectory: @escaping (String) -> Bool) {
        self.options = options
        self.environment = environment
        self.home = home + "/.dt"
        self.remotePath = remotePath
        self.isDirectory = isDirectory
        let mount = environment.nonEmpty("DTMOUNTPOINT") ?? "/nfs/"
        mountPoint = mount.hasSuffix("/") ? mount : mount + "/"
        configuration = CDEPaths.configuration(environment)
        installation = CDEPaths.installation(environment)
        data = environment.nonEmpty("CDE_DATA_TOP") ?? installation
        build()
    }

    // MARK: - building

    /// The variables that name applications, or one kind of their files.
    private struct Request {
        var system: String?
        var user: String?
    }

    private func request(_ system: String, _ user: String) -> Request {
        Request(system: environment.nonEmpty(system), user: environment.nonEmpty(user))
    }

    private mutating func build() {
        let system = configuration + "/appconfig", factory = data + "/appconfig"
        let applications = request("DTSPSYSAPPHOSTS", "DTSPUSERAPPHOSTS")
        let all = list([home, system, factory], system)

        // Applications. The others go through the directories found here.
        let found = options.user != nil ? all : combine(
            nil, applications, [home], system, [factory])
        let directories = unique(found.filter { exists(local($0)) }.map(local))
        // Help volumes and icons come with the applications.
        let gathered = directories.joined(separator: ",")

        let databases = options.user != nil
            ? [applications.user, applications.system].compactMap { $0 }.flatMap { list([$0], system) }
                + (applications.system == nil ? all : [])
            : combine(request("DTSPSYSDATABASEHOSTS", "DTSPUSERDATABASEHOSTS"), applications, [home], system, [factory])

        func withApplications(_ kind: Request, _ last: [String]) -> [Place] {
            let found = Request(system: gathered, user: applications.user)
            if options.user != nil { return list([gathered], system) }
            guard kind.system == nil else { return combine(kind, found, [home], system, last) }
            return list([kind.user, applications.user, gathered].compactMap { $0 }, system)
        }
        var icons = withApplications(request("DTSPSYSICON", "DTSPUSERICON"), [system, factory])
        let help = withApplications(request("DTSPSYSHELP", "DTSPUSERHELP"), [factory])
        let libraries = options.user != nil && applications.system != nil
            ? list([applications.system!], configuration)
            : combine(request("DTSPSYSINFOLIB", "DTSPUSERINFOLIB"), applications, [], configuration, [data])

        let named = Set([applications.system, applications.user].compactMap { $0 }
            .flatMap { PlaceList($0, configuration: system).places.map(\.path) } + directories)

        variables = [
            Variable(name: "DTAPPSEARCHPATH", elements: unique(directories.flatMap {
                isInHome($0) ? [$0 + "/appmanager"] : [$0 + "/appmanager/%L", $0 + "/appmanager/C"]
            }), separator: ":"),
            Variable(name: "DTDATABASESEARCHPATH", elements: databaseElements(databases, named, [system, factory]), separator: ","),
        ]
        for (name, suffixes) in [("XMICON", ["%B%M.pm", "%B%M.bm", "%B"]), ("XMICONBM", ["%B%M.bm", "%B%M.pm", "%B"])] {
            let places = icons
            if options.user == nil, let old = environment.nonEmpty(name + "SEARCHPATH") {
                // Only its plain directories stay; the patterns come again.
                icons += list([old], system)
            }
            variables.append(Variable(name: name + "SEARCHPATH",
                                      elements: elements(unique(icons), "icons", named, [system, factory], suffixes), separator: ":"))
            icons = places
        }
        variables += [
            Variable(name: "DTHELPSEARCHPATH",
                     elements: elements(help, "help", named, [system, factory], ["%H", "%H.sdl", "%H.hv"]), separator: ":"),
            Variable(name: "DTINFOLIBSEARCHPATH",
                     elements: elements(libraries, "infolib", named, [configuration, data], ["%I.dti"]), separator: ":"),
            Variable(name: "DTINFOLIBDEFAULT", elements: ["cde"], separator: ":"),
            Variable(name: "MANPATH", elements: manuals(), separator: ":"),
        ]
    }

    private func list(_ texts: [String], _ configuration: String) -> [Place] {
        PlaceList(texts.joined(separator: ","), configuration: configuration).places
    }

    /// The user's places first, then the administrator's, then those of the
    /// installation. Who names the local host decides where its own
    /// configuration comes; otherwise that is before the administrator's.
    private func combine(_ kind: Request?, _ applications: Request, _ home: [String], _ configuration: String,
                         _ last: [String]) -> [Place] {
        func namesLocalHost(_ text: String?) -> Bool {
            text.map { list([$0], configuration).contains(Place(host: Place.localHost, path: configuration)) } ?? false
        }
        var own = [kind?.user, applications.user].compactMap { $0 } + home
        var kindSystem = kind?.system.map { list([$0], configuration) } ?? []
        if !namesLocalHost(kind?.system), !namesLocalHost(applications.system) {
            own.append(configuration)
        } else if namesLocalHost(applications.system) {
            kindSystem.removeAll { $0 == Place(host: Place.localHost, path: configuration) }
        }
        return unique(list(own, configuration) + kindSystem
            + list([applications.system].compactMap { $0 } + last, configuration))
    }

    private func manuals() -> [String] {
        let usual = "/usr/share/man/%L:/usr/share/man:/usr/contrib/man/%L:/usr/contrib/man:/usr/local/man/%L:/usr/local/man"
        let places = list([installation + "/man", environment.nonEmpty("DTMANPATH"), environment.nonEmpty("MANPATH") ?? usual]
            .compactMap { $0 }, configuration + "/appconfig")
        return unique(places.map(local).filter(exists))
    }

    // MARK: - elements

    private func databaseElements(_ places: [Place], _ named: Set<String>, _ own: [String]) -> [String] {
        unique(places.flatMap { place -> [String] in
            let directory = local(place), types = directory + "/types"
            if isInHome(place.path) { return exists(types) ? [types] : [] }
            // The name of the host stays: the actions from there run there.
            let shown = place.isLocal ? place.path : place.host + ":" + place.path
            guard isOfApplications(place, named, own) else { return exists(directory) ? [shown] : [] }
            return (exists(types) ? [shown + "/types/%L"] : []) + (exists(types + "/C") ? [shown + "/types/C"] : [])
        })
    }

    private func elements(_ places: [Place], _ kind: String, _ named: Set<String>, _ own: [String], _ names: [String]) -> [String] {
        func with(_ directory: String) -> [String] { names.map { directory + "/" + $0 } }
        return unique(places.flatMap { place -> [String] in
            let directory = local(place), files = directory + "/" + kind
            if isInHome(place.path) {
                guard exists(files) else { return [] }
                guard kind != "icons", let session = environment.nonEmpty("DTUSERSESSION") else { return with(files) }
                return with(files + "/" + session) + with(files)
            }
            guard isOfApplications(place, named, own) else { return exists(directory) ? with(directory) : [] }
            return (exists(files) ? with(files + "/%L") : []) + (exists(files + "/C") ? with(files + "/C") : [])
        })
    }

    /// Is it a directory with types, icons, help…, not one of them?
    private func isOfApplications(_ place: Place, _ named: Set<String>, _ own: [String]) -> Bool {
        let directory = local(place)
        return named.contains(place.path) || named.contains(directory) || own.contains { $0 == place.path || directory.hasSuffix($0) }
    }

    private func isInHome(_ path: String) -> Bool { (path + "/").contains(home + "/") }

    private func exists(_ path: String) -> Bool { options.keepsMissing || isDirectory(path) }

    private func local(_ place: Place) -> String {
        guard !place.isLocal else { return place.path }
        guard !options.avoidsToolTalk, var path = remotePath(place.host, place.path) else {
            return mountPoint + place.host + place.path
        }
        let automounter = environment.nonEmpty("DTAUTOMOUNTPOINT") ?? "/tmp_mnt"
        if options.cutsAutomounter, path.hasPrefix(automounter + "/") { path.removeFirst(automounter.count) }
        return path
    }

    private func unique<T: Hashable>(_ values: [T]) -> [T] {
        var seen = Set<T>()
        return values.filter { seen.insert($0).inserted }
    }

    // MARK: - output

    /// Commands for the shell that evaluates them.
    public var commands: String {
        variables.map { variable in
            let value = ShellQuoting.quote(variable.value)
            return options.isCShell ? "setenv \(variable.name) \(value);\n"
                : "\(variable.name)=\(value);\nexport \(variable.name);\n"
        }.joined()
    }

    public var description: String {
        "DTMOUNTPOINT: \(mountPoint)\n" + variables.map { variable in
            if variable.name == "DTINFOLIBDEFAULT" { return "\(variable.name): \(variable.value)\n" }
            return "\(variable.name):\n" + variable.elements.map { "\t\($0)\n" }.joined() + (variable.elements.isEmpty ? "" : "\n")
        }.joined()
    }

    /// What every user has for their own actions, icons and help.
    public static func createHomeDirectories(_ home: String) throws {
        for (name, mode) in [("", 0o755), ("/types", 0o775), ("/icons", 0o775), ("/appmanager", 0o775), ("/help", 0o775)] {
            let path = home + "/.dt" + name
            guard !FileManager.default.fileExists(atPath: path) else { continue }
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: mode])
        }
    }
}
