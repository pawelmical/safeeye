import Foundation
#if DEBUG
if CommandLine.arguments.contains("--drive-receiver") {
    ReceiverDriver.run()
    exit(0)
}
#endif
SafeEyeMenu.main()
