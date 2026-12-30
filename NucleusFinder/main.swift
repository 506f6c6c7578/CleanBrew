import Foundation

@_silgen_name("NSExtensionMain")
private func runExtension(_ count: Int32, _ arguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32

exit(runExtension(CommandLine.argc, CommandLine.unsafeArgv))
