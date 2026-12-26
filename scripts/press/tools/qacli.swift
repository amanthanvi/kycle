import Foundation

// usage: qacli <command>   sends one command to the Debug build's command-line port and prints the reply. Exits
// with 1 if the app replies "error", as it does to a command it could not carry out.
// The port is fixed to the Debug bundle's, so it can never reach an installed release build.
let port = "com.amanthanvi.kycle.dev.cli"
let command = CommandLine.arguments[1]
guard let remote = CFMessagePortCreateRemote(nil, port as CFString) else {
    FileHandle.standardError.write("no port\n".data(using: .utf8)!)
    exit(2)
}
var reply: Unmanaged<CFData>?
let status = CFMessagePortSendRequest(remote, 0, command.data(using: .utf8)! as CFData, 5, 5, CFRunLoopMode.defaultMode.rawValue, &reply)
guard status == 0, let data = reply?.takeRetainedValue() as Data? else {
    FileHandle.standardError.write("status \(status)\n".data(using: .utf8)!)
    exit(3)
}
let text = String(data: data, encoding: .utf8) ?? ""
print(text)
exit(text == "\"error\"" ? 1 : 0)
