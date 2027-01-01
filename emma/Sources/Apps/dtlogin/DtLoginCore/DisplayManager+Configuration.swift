#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension DisplayManager {
    // MARK: Xservers

    private static let acceptableTypes = [
        DisplayType(location: .local, lifetime: .permanent, origin: .fromFile),
        DisplayType(location: .foreign, lifetime: .permanent, origin: .fromFile),
    ]

    /// ScanServers: false, ако файлът не може да се отвори.
    @discardableResult
    public func scanServers() -> Bool {
        guard let servers = config.servers else {
            logger.error(message(19, "Can not access servers file %1$s\n", [""]))
            return false
        }
        if servers.hasPrefix("/") {
            guard let bytes = readFileBytes(servers) else {
                logger.error(message(0, "Can not access servers file %1$s\n", [servers]))
                return false
            }
            if serversModTime == 0 {
                var st = stat()
                if stat(servers, &st) == 0 { serversModTime = Int(st.st_mtim.tv_sec) }
            }
            let text = String(decoding: bytes, as: UTF8.self)
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                parseDisplay(String(line))
            }
        } else {
            parseDisplay(servers)
        }
        return true
    }

    /// ParseDisplay (file.c): разбира ред и създава/обновява дисплей.
    @discardableResult
    func parseDisplay(_ source: String) -> Bool {
        let words = XserversParser.splitIntoWords(source)
        if words.isEmpty { return false }
        if words.count < 2 {
            logger.error(message(20, "Missing display type for %1$s\n", [words[0]]))
            return false
        }

        let hostname: () -> String = { [unowned self] in
            let h = XserversParser.currentHostname()
            if self.addressResolver.ipv4Address(ofHost: h) == nil {
                self.logger.error(self.message(21, "Hostname %1$s is invalid. Setting DISPLAY to ':0'\n", [h]))
                return ""
            }
            return h
        }
        guard let entry = XserversParser.parse(line: source, hostname: hostname) else { return false }

        if entry.typeName == "local_uid" {
            logger.debug("Xservers 'local_uid' pseudo user = \(entry.pseudoUser ?? "")\n")
            if let name = entry.pseudoUser, let p = users.passwd(named: name) {
                setPseudoUser(PseudoUser(uid: p.uid, gid: p.gid))
            } else {
                logger.debug("Could not get password entry for user name '\(entry.pseudoUser ?? "")'\n")
            }
        }

        if !DisplayManager.acceptableTypes.contains(entry.type) {
            logger.error(message(22, "Unacceptable display type %1$s for display %2$s\n",
                                 [entry.typeName, entry.name]))
        }

        let d: ManagedDisplay
        if let existing = displays.find(name: entry.name) {
            d = existing
            d.state = .oldEntry
            if let cls = entry.displayClass, cls != d.displayClass { d.displayClass = cls }
            logger.debug("Found existing display:  \(d.name) \(d.displayClass ?? "") \(entry.typeName)")
        } else {
            guard let created = displays.new(name: entry.name, displayClass: entry.displayClass) else { return false }
            d = created
            logger.debug("Found new display:  \(d.name) \(d.displayClass ?? "") \(entry.typeName)")
        }
        d.displayType = entry.type
        d.argv = entry.argv
        logger.debug(entry.argv.map { " " + $0 }.joined() + "\n")

        if let g = entry.gettyLine, !g.isEmpty { d.gettyLine = g }
        if d.gettyLine == "None" || d.gettyLine == "none" { d.gettyLine = "??" }
        return true
    }

    // MARK: файлове и време

    private func mtime(_ path: String?) -> Int? {
        guard let path = path, !path.isEmpty else { return nil }
        var st = stat()
        return stat(path, &st) == 0 ? Int(st.st_mtim.tv_sec) : nil
    }

    func setConfigFileTime() { if let t = mtime(config.configFile) { configModTime = t } }
    func setAccessFileTime() { if let t = mtime(config.accessFile) { accessFileModTime = t } }

    /// MakeLangList
    func makeLangList() {
        let list = LanguageList.make(nlsDir: languageDirectory, timeout: config.langListTimeout) { [unowned self] in
            self.logger.error(self.message(60,
                "Scan of %1$s directory exceeded %2$d seconds. Terminating scan...\n",
                [self.languageDirectory, String(self.config.langListTimeout)]))
        }
        languageList = list.joined(separator: " ") + " "
    }

    public func rescanServers() {
        logger.debug("Rescanning servers\n")
        logger.info(message(0, "Rebuilding default language list from %1$s\n", [languageDirectory]))
        makeLangList()
        logger.info(message(0, "Rescanning both config and servers files\n"))
        displays.forEach { $0.state = .missingEntry }                   // MarkDisplay
        displays.forEach { d in                                         // KillDisplay
            logger.debug("Sending HUP to display \(d.name)\n")
            if d.pid > 0 { killProcess(pid_t(d.pid), SIGHUP) }          // НЕ kill(-1, ...): виж бележката
        }
        loader.reinit()
        loader.loadDMResources()
        applyConfig()
        scanServers()
        setAccessFileTime()
        access.scan()
        startDisplays()
    }

    /// RescanIfMod
    public func rescanIfMod() {
        if let t = mtime(config.configFile), t != configModTime {
            logger.debug("Config file \(config.configFile ?? "") has changed, rereading\n")
            logger.info(message(0, "Rereading configuration file %1$s\n", [config.configFile ?? ""]))
            configModTime = t
            loader.reinit()
            loader.loadDMResources()
            applyConfig()
        }
        if let servers = config.servers, servers.hasPrefix("/"), let t = mtime(servers), t != serversModTime {
            logger.debug("Servers file \(servers) has changed, rescanning\n")
            logger.info(message(0, "Rereading servers file %1$s\n", [servers]))
            serversModTime = t
            displays.forEach { $0.state = .missingEntry }
            scanServers()
        }
        if let file = config.accessFile, !file.isEmpty, let t = mtime(file), t != accessFileModTime {
            logger.debug("Access file \(file) has changed, rereading\n")
            logger.info(message(0, "Rereading access file %1$s\n", [file]))
            accessFileModTime = t
            access.scan()
        }
    }
}
