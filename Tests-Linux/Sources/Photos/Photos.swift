// Nachbau der Teile von Photos, die FotoAblage.swift benutzt. Gesichertes landet in TestFotos.
import Foundation
import TestHilfen

public enum PHAccessLevel: Int, Sendable { case addOnly = 1, readWrite = 2 }
public enum PHAuthorizationStatus: Int, Sendable { case notDetermined = 0, restricted, denied, authorized, limited }
public enum PHAssetResourceType: Int, Sendable { case photo = 1 }
public enum PHAssetCollectionType: Int, Sendable { case album = 1, smartAlbum, moment }
public enum PHAssetCollectionSubtype: Int, Sendable { case albumRegular = 2, any = 2147483647 }

open class PHObject: @unchecked Sendable {
    open var localIdentifier: String
    init(id: String) { localIdentifier = id }
}

open class PHObjectPlaceholder: PHObject, @unchecked Sendable {}

open class PHAssetCollection: PHObject, @unchecked Sendable {
    public let localizedTitle: String?
    init(id: String, titel: String) {
        localizedTitle = titel
        super.init(id: id)
    }
    open class func fetchAssetCollections(withLocalIdentifiers identifiers: [String], options: PHFetchOptions?) -> PHFetchResult<PHAssetCollection> {
        PHFetchResult(TestFotos.sammlungen { identifiers.contains($0.id) })
    }
    open class func fetchAssetCollections(with type: PHAssetCollectionType, subtype: PHAssetCollectionSubtype, options: PHFetchOptions?) -> PHFetchResult<PHAssetCollection> {
        let gesucht = (options?.predicate as? TestTitelPraedikat)?.titel
        return PHFetchResult(TestFotos.sammlungen { gesucht == nil || $0.titel == gesucht })
    }
}

open class PHFetchResult<ObjectType: AnyObject>: @unchecked Sendable {
    let objekte: [ObjectType]
    init(_ objekte: [ObjectType]) { self.objekte = objekte }
    open var firstObject: ObjectType? { objekte.first }
    open var count: Int { objekte.count }
}

open class PHFetchOptions {
    open var predicate: NSPredicate?
    public init() {}
}

open class PHAssetResourceCreationOptions {
    open var originalFilename: String?
    public init() {}
}

open class PHAssetChangeRequest {
    let testID: String
    public required init() { testID = TestFotos.neueID("asset") }
    open var placeholderForCreatedAsset: PHObjectPlaceholder? { PHObjectPlaceholder(id: testID) }
}

open class PHAssetCreationRequest: PHAssetChangeRequest {
    open class func forAsset() -> Self {
        let anfrage = self.init()
        TestFotos.inTransaktion { $0.neueAssets.append((anfrage.testID, nil)) }
        return anfrage
    }
    open func addResource(with type: PHAssetResourceType, fileURL: URL, options: PHAssetResourceCreationOptions?) {
        let name = options?.originalFilename ?? fileURL.lastPathComponent
        let vorhanden = FileManager.default.fileExists(atPath: fileURL.path)
        let id = testID
        TestFotos.inTransaktion { t in
            if let i = t.neueAssets.firstIndex(where: { $0.id == id }) { t.neueAssets[i].datei = vorhanden ? name : nil }
        }
    }
}

open class PHAssetCollectionChangeRequest {
    let albumID: String
    public init?(for assetCollection: PHAssetCollection) { albumID = assetCollection.localIdentifier }
    init(neuesAlbum titel: String) {
        let id = TestFotos.neueID("album")
        albumID = id
        TestFotos.inTransaktion { $0.neueAlben.append((id, titel)) }
    }
    open class func creationRequestForAssetCollection(withTitle title: String) -> PHAssetCollectionChangeRequest {
        PHAssetCollectionChangeRequest(neuesAlbum: title)
    }
    open func addAssets(_ assets: NSArray) {
        let ids = assets.compactMap { ($0 as? PHObject)?.localIdentifier }
        let album = albumID
        TestFotos.inTransaktion { $0.zuordnungen.append((album, ids)) }
    }
}

open class PHPhotoLibrary: @unchecked Sendable {
    private static let instanz = PHPhotoLibrary()
    open class func shared() -> PHPhotoLibrary { instanz }
    open class func authorizationStatus(for accessLevel: PHAccessLevel) -> PHAuthorizationStatus {
        TestFotos.z.mit { $0.status[accessLevel] ?? .notDetermined }
    }
    open class func requestAuthorization(for accessLevel: PHAccessLevel) async -> PHAuthorizationStatus {
        TestFotos.z.mit { z in
            z.anfragen.append(accessLevel)
            let antwort = z.antwort[accessLevel] ?? .denied
            z.status[accessLevel] = antwort
            return antwort
        }
    }
    open func performChanges(_ changeBlock: @escaping @Sendable () -> Void) async throws {
        try await withCheckedThrowingContinuation { (fortsetzung: CheckedContinuation<Void, Error>) in
            DispatchQueue.global().async {
                TestFotos.z.mit { $0.transaktion = TestFotos.Transaktion() }
                changeBlock()
                if let fehler = TestFotos.abschliessen() {
                    fortsetzung.resume(throwing: fehler)
                } else {
                    fortsetzung.resume()
                }
            }
        }
    }
}

/// Steuerung und Inhalt der nachgebauten Fotos-App.
public enum TestFotos {
    public struct Asset: Sendable { public let id: String; public let datei: String }
    public struct Album: Sendable { public let id: String; public let titel: String; public var inhalt: [String] }

    struct Transaktion {
        var neueAssets: [(id: String, datei: String?)] = []
        var neueAlben: [(id: String, titel: String)] = []
        var zuordnungen: [(album: String, assets: [String])] = []
    }
    struct Zustand {
        var status: [PHAccessLevel: PHAuthorizationStatus] = [.addOnly: .notDetermined, .readWrite: .notDetermined]
        var antwort: [PHAccessLevel: PHAuthorizationStatus] = [.addOnly: .authorized, .readWrite: .authorized]
        var anfragen: [PHAccessLevel] = []
        var assets: [Asset] = []
        var alben: [Album] = []
        var transaktion: Transaktion?
        var speichernFehler = false
        var zaehler = 0
    }
    static let z = TestLock(Zustand())
    /// Linux-Ersatz für NSPredicate(format: "title = %@", titel) – Prädikat-Texte gibt es dort nicht.
    /// Das Testskript ersetzt diesen einen Aufruf in der kopierten FotoAblage.swift.
    public static func praedikat(format: String, _ titel: String) -> NSPredicate {
        precondition(format == "title = %@", "unerwartetes Prädikat: \(format)")
        return TestTitelPraedikat(titel: titel)
    }

    public static var assets: [Asset] { z.aktuell.assets }
    public static var alben: [Album] { z.aktuell.alben }
    public static var anfragen: [PHAccessLevel] { z.aktuell.anfragen }
    public static func zuruecksetzen() { z.mit { $0 = Zustand() } }
    public static func setzeStatus(_ ebene: PHAccessLevel, _ status: PHAuthorizationStatus) { z.mit { $0.status[ebene] = status } }
    public static func setzeAntwort(_ ebene: PHAccessLevel, _ status: PHAuthorizationStatus) { z.mit { $0.antwort[ebene] = status } }
    public static func setzeSpeichernFehler(_ an: Bool) { z.mit { $0.speichernFehler = an } }

    static func neueID(_ art: String) -> String { z.mit { $0.zaehler += 1; return "\(art)-\($0.zaehler)" } }
    static func inTransaktion(_ aenderung: (inout Transaktion) -> Void) {
        z.mit { zustand in
            guard zustand.transaktion != nil else { return }
            aenderung(&zustand.transaktion!)
        }
    }
    static func sammlungen(_ passt: (Album) -> Bool) -> [PHAssetCollection] {
        z.aktuell.alben.filter(passt).map { PHAssetCollection(id: $0.id, titel: $0.titel) }
    }
    static func abschliessen() -> Error? {
        z.mit { zustand -> Error? in
            guard let t = zustand.transaktion else { return nil }
            zustand.transaktion = nil
            if zustand.speichernFehler, !t.neueAssets.isEmpty {
                return NSError(domain: "PHPhotosErrorDomain", code: 3300, userInfo: [NSLocalizedDescriptionKey: "Die Fotos-App hat das Speichern abgelehnt."])
            }
            if t.neueAssets.contains(where: { $0.datei == nil }) {
                return NSError(domain: "PHPhotosErrorDomain", code: 3302, userInfo: [NSLocalizedDescriptionKey: "Datei nicht gefunden."])
            }
            zustand.assets += t.neueAssets.map { Asset(id: $0.id, datei: $0.datei ?? "") }
            zustand.alben += t.neueAlben.map { Album(id: $0.id, titel: $0.titel, inhalt: []) }
            for zuordnung in t.zuordnungen {
                if let i = zustand.alben.firstIndex(where: { $0.id == zuordnung.album }) {
                    zustand.alben[i].inhalt += zuordnung.assets
                }
            }
            return nil
        }
    }
}

final class TestTitelPraedikat: NSPredicate {
    let titel: String
    init(titel: String) {
        self.titel = titel
        super.init(value: true)
    }
    required init?(coder: NSCoder) { nil }
}
