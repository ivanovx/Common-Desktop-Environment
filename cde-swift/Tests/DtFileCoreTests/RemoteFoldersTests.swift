@testable import DtFileCore
import XCTest

final class RemoteFoldersTests: XCTestCase {
    func testLongestMountDecides() {
        let mounts = """
            /dev/sda1 / ext4 rw 0 0
            server:/home /home nfs4 rw 0 0
            /dev/sdb1 /home/local ext4 rw 0 0
            me@host: /mnt/my\\040host fuse.sshfs rw 0 0
            /dev/sdc1 /mnt/usb fuseblk rw 0 0
            """
        func remote(_ path: String) -> Bool { RemoteFolders.isRemote(path, mounts: mounts) }
        XCTAssertFalse(remote("/etc"))
        XCTAssertTrue(remote("/home/ivan"))
        XCTAssertTrue(remote("/home"))
        XCTAssertFalse(remote("/home/local/x"))
        XCTAssertFalse(remote("/homework"))
        XCTAssertTrue(remote("/mnt/my host/a"))
        XCTAssertFalse(remote("/mnt/usb"))
    }
}
