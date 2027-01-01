// dtcheckpass: the setuid program behind the lock of the screen on systems
// where a program without root cannot check the password of its own user.

import Foundation
import PAMCore

exit(PasswordHelper.main(CommandLine.arguments))
