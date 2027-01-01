import CX11
import CXext
#if canImport(Glibc)
import Glibc
#endif

/// One System V shared memory segment attached to the X server (MIT-SHM).
///
/// Cairo draws straight into it and XShmPutImage tells the server where the
/// pixels are: nothing is copied through the socket. The segment is marked
/// for removal as soon as both sides are attached, so it disappears with
/// the process even after a crash.
final class SharedSegment {
    let info: UnsafeMutablePointer<XShmSegmentInfo>
    let size: Int
    private weak var blitter: XImageBlitter?
    /// False when the server has refused; `deinit` runs then too.
    private let isAttached: Bool

    var address: UnsafeMutableRawPointer { UnsafeMutableRawPointer(info.pointee.shmaddr!) }

    init?(blitter: XImageBlitter, size: Int) {
        let id = shmget(0 /* IPC_PRIVATE */, size, 0o1000 /* IPC_CREAT */ | 0o600)
        guard id >= 0 else { return nil }
        guard let address = shmat(id, nil, 0), address != UnsafeMutableRawPointer(bitPattern: -1) else {
            shmctl(id, 0 /* IPC_RMID */, nil)
            return nil
        }
        info = .allocate(capacity: 1)
        info.initialize(to: XShmSegmentInfo())
        info.pointee.shmid = id
        info.pointee.shmaddr = address.assumingMemoryBound(to: CChar.self)
        info.pointee.readOnly = 1
        self.size = size
        self.blitter = blitter
        isAttached = blitter.attachChecked(info)
        shmctl(id, 0 /* IPC_RMID */, nil)
        guard isAttached else { return nil }
    }

    deinit {
        if isAttached, let blitter, !blitter.isClosed {
            // The server must stop reading before the memory goes away.
            blitter.finishUploads()
            XShmDetach(blitter.display, info)
        }
        shmdt(info.pointee.shmaddr)
        info.deallocate()
    }
}

/// Set while attachChecked() waits for the server's verdict.
nonisolated(unsafe) private var attachFailed = false

extension XImageBlitter {
    /// XShmAttach fails asynchronously (BadAccess) when the server cannot
    /// reach our memory, e.g. over the network. Catch that error once here
    /// instead of letting the program's error handler see it.
    func attachChecked(_ info: UnsafeMutablePointer<XShmSegmentInfo>) -> Bool {
        XSync(display, 0)
        attachFailed = false
        let previous = XSetErrorHandler { _, _ in attachFailed = true; return 0 }
        let status = XShmAttach(display, info)
        XSync(display, 0)
        XSetErrorHandler(previous)
        return status != 0 && !attachFailed
    }
}
