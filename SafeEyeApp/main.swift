import Foundation
#if DEBUG
if CommandLine.arguments.contains("--drive-receiver") {
    ReceiverDriver.run()
    exit(0)
}
if CommandLine.arguments.contains("--diagnose-clipboard") {
    ClipboardDiagnosis.run()
    exit(0)
}
#endif
SafeEyeMenu.main()
