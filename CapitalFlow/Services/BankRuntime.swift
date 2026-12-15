import Darwin
import Foundation

struct BankRequest: Encodable, Sendable {
    let action: String
    var login: String? = nil
    var password: String? = nil
    var index: Int? = nil
    var code: String? = nil
    var month: String? = nil
    var bank = "boursorama"
}

struct SavedBankLogin: Codable {
    static func key(_ bank: String) -> String { "bank.credentials." + bank }
    let login: String
    let password: String

    static func load(_ bank: String) -> Self? {
        try? JSONDecoder().decode(Self.self, from: Data(Keychain.read(key(bank)).utf8))
    }

    func save(_ bank: String) throws {
        let data = try JSONEncoder().encode(self)
        try Keychain.write(String(decoding: data, as: UTF8.self), name: Self.key(bank))
    }
}

struct BankReply: Decodable, Sendable {
    struct AccountItem: Decodable, Identifiable, Sendable {
        let index: Int
        let label: String
        let balance: String?
        let currency: String?
        var id: Int { index }
    }
    struct Operation: Decodable, Sendable {
        let date: String?
        let label: String?
        let amount: String?
    }
    let accounts: [AccountItem]?
    let transactions: [Operation]?
    let challenge: String?
    let error: String?
    let historyLimited: Bool?
}

final class BankRuntime: @unchecked Sendable {
    static let shared = BankRuntime()
    private let queue = DispatchQueue(label: "fr.capitalflow.woob")
    private var library: UnsafeMutableRawPointer?
    private var initialized = false
    private typealias VoidFunction = @convention(c) () -> Void
    private typealias Run = @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Int32
    private typealias Ensure = @convention(c) () -> Int32
    private typealias Release = @convention(c) (Int32) -> Void
    private typealias SaveThread = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias Lookup = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
    private typealias Dictionary = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias Item = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
    private typealias UTF8 = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?

    private init() {}

    static var available: Bool {
        guard let frameworks = Bundle.main.privateFrameworksURL else { return false }
        return FileManager.default.fileExists(atPath: frameworks.appendingPathComponent("Python.framework/Python").path)
    }

    func request(_ request: BankRequest) async throws -> BankReply {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try self.run(request) }) }
        }
    }

    private func symbol<T>(_ name: String, as type: T.Type) throws -> T {
        guard let library, let address = dlsym(library, name) else {
            throw AppError.invalid("Composant Python indisponible : \(name).")
        }
        return unsafeBitCast(address, to: type)
    }

    private func run(_ request: BankRequest) throws -> BankReply {
        let root = Bundle.main.bundleURL
        let pythonHome = root.appendingPathComponent("python")
        if library == nil {
            guard Self.available, let frameworks = Bundle.main.privateFrameworksURL else {
                throw AppError.invalid("Woob est disponible dans la version expérimentale.")
            }
            library = dlopen(frameworks.appendingPathComponent("Python.framework/Python").path, RTLD_NOW | RTLD_GLOBAL)
        }
        let execute = try symbol("PyRun_SimpleStringFlags", as: Run.self)
        let ensure = try symbol("PyGILState_Ensure", as: Ensure.self)
        let release = try symbol("PyGILState_Release", as: Release.self)
        if !initialized {
            let initialize = try symbol("Py_Initialize", as: VoidFunction.self)
            let saveThread = try symbol("PyEval_SaveThread", as: SaveThread.self)
            guard FileManager.default.fileExists(atPath: pythonHome.appendingPathComponent("lib/python3.13/encodings/__init__.py").path) else {
                throw AppError.invalid("Bibliothèque standard Python absente.")
            }
            setenv("PYTHONHOME", pythonHome.path, 1)
            setenv("PYTHONPATH", root.appendingPathComponent("app_packages").path, 1)
            setenv("PYTHONDONTWRITEBYTECODE", "1", 1)
            initialize()
            unsetenv("PYTHONHOME")
            unsetenv("PYTHONPATH")
            unsetenv("PYTHONDONTWRITEBYTECODE")
            _ = saveThread()
            initialized = true
        }
        let state = ensure()
        defer { release(state) }
        guard let path = Bundle.main.executableURL?.path else {
            throw AppError.invalid("Exécutable CapitalFlow introuvable.")
        }
        let executable = Data(path.utf8).base64EncodedString()
        let module = Data(root.appendingPathComponent("app/woobtest").path.utf8).base64EncodedString()
        let payload = try JSONEncoder().encode(request).base64EncodedString()
        let code = """
        import base64, sys
        sys.executable = base64.b64decode('\(executable)').decode()
        _cf_path = base64.b64decode('\(module)').decode()
        if _cf_path not in sys.path:
            sys.path.insert(0, _cf_path)
        from capitalflow_bridge import execute
        _cf_reply = execute(base64.b64decode('\(payload)'))
        """
        guard execute(code, nil) == 0 else {
            throw AppError.invalid("Le connecteur Woob n’a pas pu être exécuté.")
        }
        let lookup = try symbol("PyImport_AddModule", as: Lookup.self)
        let dictionary = try symbol("PyModule_GetDict", as: Dictionary.self)
        let item = try symbol("PyDict_GetItemString", as: Item.self)
        let utf8 = try symbol("PyUnicode_AsUTF8", as: UTF8.self)
        guard let main = lookup("__main__"), let globals = dictionary(main),
              let reply = item(globals, "_cf_reply"), let data = utf8(reply) else {
            throw AppError.invalid("Réponse du connecteur illisible.")
        }
        let json = Data(String(cString: data).utf8)
        _ = execute("del _cf_reply", nil)
        return try JSONDecoder().decode(BankReply.self, from: json)
    }
}
