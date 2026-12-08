//
//  FotoAblage.swift
//  Lernbrille
//
//  Sichert Fotos in der Fotos-App – auf Wunsch zusätzlich im Album „Lernbrille“.
//
//  Wichtig: Mit der Berechtigung „Nur hinzufügen“ darf eine App laut Apple
//  keine Alben lesen oder anlegen. Für das Album braucht es vollen Zugriff.
//  Deshalb ist das Album ein Schalter, den du bewusst einschaltest.
//

import Foundation
import Photos

/// Antwort auf die Frage nach vollem Fotozugriff.
nonisolated enum Vollzugriff: Sendable {
    case ja, nurAusgewaehlte, nein
}

nonisolated enum FotoAblage {
    static let albumName = "Lernbrille"

    /// Darf die App Fotos hinzufügen? Fragt beim ersten Mal nach („Nur hinzufügen“).
    static func hinzufuegenErlaubt() async -> Bool {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        return status == .authorized || status == .limited
    }

    /// Hat die App vollen Fotozugriff? Nur dann kann sie das Album anlegen und füllen.
    static var hatVollzugriff: Bool {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
    }

    /// Fragt nach vollem Zugriff (nur für das Album nötig).
    static func vollzugriffAnfragen() async -> Vollzugriff {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        switch status {
        case .authorized: return .ja
        case .limited: return .nurAusgewaehlte
        default: return .nein
        }
    }

    /// Sichert die Bilddatei in der Fotos-App.
    /// Gibt zurück, ob das Foto auch im Album „Lernbrille“ gelandet ist.
    @discardableResult
    static func speichern(_ datei: URL, insAlbum: Bool) async throws -> Bool {
        var albumID: String?
        if insAlbum, hatVollzugriff {
            albumID = try? await albumFindenOderAnlegen()
        }
        let album = albumID
        let dateiname = datei.lastPathComponent

        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let optionen = PHAssetResourceCreationOptions()
            optionen.originalFilename = dateiname
            let anfrage = PHAssetCreationRequest.forAsset()
            anfrage.addResource(with: .photo, fileURL: datei, options: optionen)

            if let album,
               let sammlung = PHAssetCollection.fetchAssetCollections(
                   withLocalIdentifiers: [album], options: nil).firstObject,
               let platzhalter = anfrage.placeholderForCreatedAsset {
                PHAssetCollectionChangeRequest(for: sammlung)?.addAssets([platzhalter] as NSArray)
            }
        }
        return album != nil
    }

    /// Sucht das Album „Lernbrille“ und legt es an, falls es fehlt.
    private static func albumFindenOderAnlegen() async throws -> String? {
        if let id = albumSuchen() { return id }
        let name = albumName
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            _ = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
        }
        return albumSuchen()
    }

    private static func albumSuchen() -> String? {
        let optionen = PHFetchOptions()
        optionen.predicate = NSPredicate(format: "title = %@", albumName)
        return PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .albumRegular, options: optionen).firstObject?.localIdentifier
    }
}
