import SwiftUI
import PhotosUI
import Photos
import Combine
import UniformTypeIdentifiers
import AVKit

enum VaultSortOrder: String, CaseIterable, Identifiable {
    case oldest
    case newest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oldest: return "Oldest First"
        case .newest: return "Newest First"
        }
    }

    var icon: String {
        switch self {
        case .oldest: return "arrow.up"
        case .newest: return "arrow.down"
        }
    }
}

struct VaultFolder: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let createdAt: Date
}

struct VaultItem: Identifiable, Codable {
    let id: UUID
    let filename: String
    let originalLocalIdentifier: String?
    var folderId: UUID?
}

struct VaultData: Codable {
    var folders: [VaultFolder]
    var items: [VaultItem]
}

class VaultStore: ObservableObject {
    @Published private(set) var items: [VaultItem] = []
    @Published private(set) var folders: [VaultFolder] = []
    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("vault.json")
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode(VaultData.self, from: data) {
            items = decoded.items
            folders = decoded.folders
        } else if let legacyItems = try? JSONDecoder().decode([VaultItem].self, from: data) {
            items = legacyItems
            folders = []
            save()
        }
    }

    func save() {
        let vaultData = VaultData(folders: folders, items: items)
        if let data = try? JSONEncoder().encode(vaultData) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    func add(item: VaultItem) {
        items.append(item)
        save()
    }

    func add(items newItems: [VaultItem]) {
        guard !newItems.isEmpty else { return }
        items.append(contentsOf: newItems)
        save()
    }

    @discardableResult
    func createFolder(name: String) -> VaultFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = trimmed.isEmpty ? "New Folder" : trimmed
        let folder = VaultFolder(id: UUID(), name: folderName, createdAt: Date())
        folders.append(folder)
        save()
        return folder
    }

    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let index = folders.firstIndex(where: { $0.id == id }) {
            folders[index].name = trimmed
            save()
        }
    }

    func deleteFolder(id: UUID) {
        for i in 0..<items.count {
            if items[i].folderId == id {
                items[i].folderId = nil
            }
        }
        folders.removeAll { $0.id == id }
        save()
    }

    func move(itemIDs: Set<UUID>, to folderId: UUID?) {
        for i in 0..<items.count {
            if itemIDs.contains(items[i].id) {
                items[i].folderId = folderId
            }
        }
        save()
    }

    func remove(itemsToDelete: [VaultItem]) {
        let idsToDelete = Set(itemsToDelete.map { $0.id })
        for item in itemsToDelete {
            let url = self.url(for: item)
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { idsToDelete.contains($0.id) }
        save()
    }

    func items(in folderId: UUID?, sortOrder: VaultSortOrder = .oldest) -> [VaultItem] {
        let filtered: [VaultItem]
        if let folderId = folderId {
            filtered = items.filter { $0.folderId == folderId }
        } else {
            filtered = items
        }
        return sortOrder == .newest ? Array(filtered.reversed()) : filtered
    }

    func unfiledItems(sortOrder: VaultSortOrder = .oldest) -> [VaultItem] {
        let filtered = items.filter { $0.folderId == nil }
        return sortOrder == .newest ? Array(filtered.reversed()) : filtered
    }

    func url(for item: VaultItem) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(item.filename)
    }
}

struct ImportProgressPopup: View {
    let current: Int
    let total: Int

    var progress: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(current) / Double(total), 0), 1)
    }

    private var isFinished: Bool {
        total > 0 && current >= total
    }

    private var statusSubtitle: String {
        if total <= 0 {
            return "Preparing import..."
        } else if isFinished {
            return "Saving to Vault..."
        } else {
            return "Importing \(current + 1) of \(total)..."
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.16))
                        .frame(width: 58, height: 58)

                    if isFinished {
                        Image(systemName: "checkmark")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundColor(.blue)
                    } else {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                            .scaleEffect(1.3)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: isFinished)

                VStack(spacing: 6) {
                    Text(isFinished ? "Import Complete" : "Importing Media")
                        .font(.headline)
                        .foregroundColor(.primary)

                    Text(statusSubtitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }

                VStack(spacing: 6) {
                    ProgressView(value: progress, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(.blue)
                        .frame(width: 200)

                    Text("\(Int(progress * 100))%")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                }

                Text("Please keep the app open")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.8))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .frame(maxWidth: 290)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.92)))
    }
}

@MainActor
fileprivate func importSingleAsset(_ item: PhotosPickerItem, into folderId: UUID?, vault: VaultStore) async -> (item: VaultItem, originalID: String?)? {
    if let type = item.supportedContentTypes.first {
        switch type.identifier {
        case UTType.image.identifier:
            return await importImageFile(item, into: folderId, vault: vault)
        case UTType.movie.identifier:
            return await importVideoFile(item, into: folderId, vault: vault)
        default:
            if let result = await importImageFile(item, into: folderId, vault: vault) {
                return result
            } else {
                return await importVideoFile(item, into: folderId, vault: vault)
            }
        }
    } else {
        return await importImageFile(item, into: folderId, vault: vault)
    }
}

@MainActor
fileprivate func importImageFile(_ item: PhotosPickerItem, into folderId: UUID?, vault: VaultStore) async -> (item: VaultItem, originalID: String?)? {
    guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
    guard let uiImage = UIImage(data: data) else { return nil }
    var savedData: Data?
    var ext = "jpg"
    if let jpegData = uiImage.jpegData(compressionQuality: 0.9) {
        savedData = jpegData
        ext = "jpg"
    } else if let pngData = uiImage.pngData() {
        savedData = pngData
        ext = "png"
    }
    guard let finalData = savedData else { return nil }
    let itemID = UUID()
    let filename = "\(itemID.uuidString).\(ext)"
    let tempItem = VaultItem(id: itemID, filename: filename, originalLocalIdentifier: nil, folderId: folderId)
    let url = vault.url(for: tempItem)
    guard (try? finalData.write(to: url, options: [.atomic])) != nil else { return nil }
    let originalID = item.itemIdentifier
    let vaultItem = VaultItem(id: itemID, filename: filename, originalLocalIdentifier: originalID, folderId: folderId)
    return (vaultItem, originalID)
}

@MainActor
fileprivate func importVideoFile(_ item: PhotosPickerItem, into folderId: UUID?, vault: VaultStore) async -> (item: VaultItem, originalID: String?)? {
    guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
    let ext: String = {
        if let type = item.supportedContentTypes.first {
            if type.conforms(to: .mpeg4Movie) { return "mp4" }
            if type.conforms(to: .quickTimeMovie) { return "mov" }
            if let preferred = type.preferredFilenameExtension { return preferred }
        }
        return "mov"
    }()
    let itemID = UUID()
    let filename = "\(itemID.uuidString).\(ext)"
    let tempItem = VaultItem(id: itemID, filename: filename, originalLocalIdentifier: nil, folderId: folderId)
    let url = vault.url(for: tempItem)
    guard (try? data.write(to: url, options: [.atomic])) != nil else { return nil }
    let originalID = item.itemIdentifier
    let vaultItem = VaultItem(id: itemID, filename: filename, originalLocalIdentifier: originalID, folderId: folderId)
    return (vaultItem, originalID)
}

@MainActor
fileprivate func deleteOriginalAssets(with localIdentifiers: [String]) {
    let assets = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
    guard assets.count > 0 else { return }
    let countDeleted = assets.count
    PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.deleteAssets(assets)
    }, completionHandler: { success, _ in
        if success {
            DispatchQueue.main.async {
                let currentTotal = UserDefaults.standard.integer(forKey: "totalPhotosDeleted")
                UserDefaults.standard.set(currentTotal + countDeleted, forKey: "totalPhotosDeleted")
            }
        }
    })
}

struct HiddenVaultView: View {
    @EnvironmentObject var vault: VaultStore
    @State private var selection: [PhotosPickerItem] = []
    @State private var previewConfig: VaultPreviewConfig? = nil
    @State private var isSelectionMode = false
    @State private var selectedItems: Set<UUID> = []
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var movingItemIDs: Set<UUID>? = nil
    @State private var folderToRename: VaultFolder? = nil
    @State private var renameFolderName = ""
    @State private var isImporting = false
    @State private var importCurrent = 0
    @State private var importTotal = 0
    @AppStorage("vaultSortOrder") private var sortOrderRaw = VaultSortOrder.oldest.rawValue

    private var sortOrder: VaultSortOrder {
        VaultSortOrder(rawValue: sortOrderRaw) ?? .oldest
    }

    private let columns = [
        GridItem(.adaptive(minimum: 110), spacing: 2)
    ]

    var displayedItems: [VaultItem] {
        vault.unfiledItems(sortOrder: sortOrder)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        foldersSection

                        if displayedItems.isEmpty && vault.folders.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 60))
                                    .foregroundColor(.secondary)
                                Text("No Photos or Videos")
                                    .font(.headline)
                                    .foregroundColor(.secondary)
                                Text("Tap + to import from your library")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        } else if !displayedItems.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                if !vault.folders.isEmpty {
                                    Text("Photos & Videos (\(displayedItems.count))")
                                        .font(.headline)
                                        .padding(.horizontal, 12)
                                        .foregroundColor(.secondary)
                                }

                                LazyVGrid(columns: columns, spacing: 2) {
                                    ForEach(Array(displayedItems.enumerated()), id: \.element.id) { index, item in
                                        thumbnailView(for: item)
                                            .aspectRatio(1, contentMode: .fill)
                                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                                            .clipped()
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                if isSelectionMode {
                                                    if selectedItems.contains(item.id) {
                                                        selectedItems.remove(item.id)
                                                    } else {
                                                        selectedItems.insert(item.id)
                                                    }
                                                } else {
                                                    previewConfig = VaultPreviewConfig(items: displayedItems, startIndex: index, isShuffle: false)
                                                }
                                            }
                                            .contextMenu {
                                                if !isSelectionMode && !isImporting {
                                                    Button {
                                                        movingItemIDs = [item.id]
                                                    } label: {
                                                        Label("Move to Folder...", systemImage: "folder")
                                                    }

                                                    Button(role: .destructive) {
                                                        vault.remove(itemsToDelete: [item])
                                                    } label: {
                                                        Label("Delete", systemImage: "trash")
                                                    }
                                                }
                                            }
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollDisabled(isImporting)
                .allowsHitTesting(!isImporting)

                if isImporting {
                    ImportProgressPopup(
                        current: importCurrent,
                        total: importTotal
                    )
                    .zIndex(100)
                }
            }
            .navigationBarBackButtonHidden(isImporting)
            .navigationTitle(isSelectionMode ? "Selected (\(selectedItems.count))" : "Hidden Vault")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $previewConfig) { config in
                VaultGalleryPreviewView(
                    items: config.items,
                    initialIndex: config.startIndex,
                    initialShuffle: config.isShuffle,
                    vault: vault
                )
            }
            .sheet(item: Binding<MoveItemPayload?>(
                get: { movingItemIDs != nil ? MoveItemPayload(itemIDs: movingItemIDs!) : nil },
                set: { if $0 == nil { movingItemIDs = nil } }
            )) { payload in
                MoveToFolderSheet(
                    itemIDs: payload.itemIDs,
                    currentFolderId: nil,
                    onDismiss: {
                        movingItemIDs = nil
                        if isSelectionMode {
                            isSelectionMode = false
                            selectedItems.removeAll()
                        }
                    }
                )
                .environmentObject(vault)
            }
            .alert("New Folder", isPresented: $showNewFolderAlert) {
                TextField("Folder Name", text: $newFolderName)
                Button("Cancel", role: .cancel) { newFolderName = "" }
                Button("Create") {
                    if !newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        vault.createFolder(name: newFolderName)
                    }
                    newFolderName = ""
                }
            }
            .alert("Rename Folder", isPresented: Binding<Bool>(
                get: { folderToRename != nil },
                set: { if !$0 { folderToRename = nil } }
            )) {
                TextField("Folder Name", text: $renameFolderName)
                Button("Cancel", role: .cancel) {
                    folderToRename = nil
                    renameFolderName = ""
                }
                Button("Rename") {
                    if let folder = folderToRename, !renameFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        vault.renameFolder(id: folder.id, newName: renameFolderName)
                    }
                    folderToRename = nil
                    renameFolderName = ""
                }
            }
            .toolbar {
                if isSelectionMode {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            movingItemIDs = selectedItems
                        } label: {
                            Image(systemName: "folder")
                                .foregroundColor(selectedItems.isEmpty ? .secondary : .accentColor)
                        }
                        .disabled(selectedItems.isEmpty || isImporting)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(role: .destructive) {
                            deleteSelectedItems()
                        } label: {
                            Image(systemName: "trash")
                                .foregroundColor(selectedItems.isEmpty ? .secondary : .red)
                        }
                        .disabled(selectedItems.isEmpty || isImporting)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            withAnimation {
                                isSelectionMode = false
                                selectedItems.removeAll()
                            }
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .disabled(isImporting)
                    }
                } else {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Picker("Sort Order", selection: $sortOrderRaw) {
                                ForEach(VaultSortOrder.allCases) { order in
                                    Label(order.title, systemImage: order.icon)
                                        .tag(order.rawValue)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .disabled(isImporting)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            newFolderName = ""
                            showNewFolderAlert = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                        .disabled(isImporting)
                    }
                    if !displayedItems.isEmpty {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                withAnimation {
                                    isSelectionMode = true
                                    selectedItems.removeAll()
                                }
                            } label: {
                                Image(systemName: "checkmark.circle")
                            }
                            .disabled(isImporting)
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        PhotosPicker(
                            selection: $selection,
                            maxSelectionCount: nil,
                            matching: .any(of: [.images, .videos]),
                            photoLibrary: .shared()
                        ) {
                            Image(systemName: "plus")
                        }
                        .disabled(isImporting)
                        .onChange(of: selection) { oldValue, newValue in
                            guard !newValue.isEmpty else { return }
                            let itemsToImport = newValue
                            selection = []
                            Task {
                                await importAssets(itemsToImport, into: nil)
                            }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            previewConfig = nil
            movingItemIDs = nil
            showNewFolderAlert = false
            folderToRename = nil
            isSelectionMode = false
            selectedItems.removeAll()
        }
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Folders")
                .font(.headline)
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(vault.folders) { folder in
                        NavigationLink(destination: FolderDetailView(folder: folder).environmentObject(vault)) {
                            folderCard(for: folder)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSelectionMode || isImporting)
                        .contextMenu {
                            Button {
                                folderToRename = folder
                                renameFolderName = folder.name
                            } label: {
                                Label("Rename Folder", systemImage: "pencil")
                            }

                            Button(role: .destructive) {
                                vault.deleteFolder(id: folder.id)
                            } label: {
                                Label("Delete Folder", systemImage: "trash")
                            }
                        }
                    }

                    if vault.folders.isEmpty {
                        Button {
                            newFolderName = ""
                            showNewFolderAlert = true
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 28))
                                    .foregroundColor(.blue)
                                Text("New Folder")
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(.primary)
                            }
                            .frame(width: 110, height: 100)
                            .background(Color.secondary.opacity(0.12))
                            .cornerRadius(12)
                        }
                        .disabled(isImporting)
                    }
                }
                .padding(.horizontal, 12)
            }
        }
    }

    @ViewBuilder
    private func folderCard(for folder: VaultFolder) -> some View {
        let folderItems = vault.items(in: folder.id, sortOrder: sortOrder)
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if let firstItem = folderItems.first {
                    thumbnailView(for: firstItem, showSelection: false)
                        .aspectRatio(1, contentMode: .fill)
                        .frame(width: 110, height: 75)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 110, height: 75)
                        .overlay(
                            Image(systemName: "folder.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.blue)
                        )
                }
            }
            .cornerRadius(10)

            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(folderItems.count) item\(folderItems.count == 1 ? "" : "s")")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: 110)
    }

    @ViewBuilder
    private func thumbnailView(for item: VaultItem, showSelection: Bool = true) -> some View {
        let url = vault.url(for: item)
        let ext = url.pathExtension.lowercased()
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                if ext == "jpg" || ext == "jpeg" || ext == "png" {
                    if let uiImage = UIImage(contentsOfFile: url.path) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        placeholderThumbnail
                    }
                } else if ext == "mov" || ext == "mp4" {
                    placeholderVideoThumbnail
                } else {
                    placeholderThumbnail
                }

                if ext == "mov" || ext == "mp4" {
                    Image(systemName: "play.circle.fill")
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                        .padding(6)
                }

                if isSelectionMode && showSelection {
                    let isSelected = selectedItems.contains(item.id)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundColor(isSelected ? .blue : .white.opacity(0.8))
                        .shadow(radius: 2)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private var placeholderThumbnail: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.2))
            .overlay(
                Image(systemName: "photo")
                    .foregroundColor(.secondary)
            )
    }

    private var placeholderVideoThumbnail: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.2))
            .overlay(
                Image(systemName: "video")
                    .foregroundColor(.secondary)
            )
    }

    private func deleteSelectedItems() {
        let itemsToDelete = displayedItems.filter { selectedItems.contains($0.id) }
        vault.remove(itemsToDelete: itemsToDelete)

        withAnimation {
            isSelectionMode = false
            selectedItems.removeAll()
        }
    }

    @MainActor
    private func importAssets(_ items: [PhotosPickerItem], into folderId: UUID?) async {
        guard !items.isEmpty else { return }

        withAnimation(.easeInOut(duration: 0.25)) {
            isImporting = true
            importCurrent = 0
            importTotal = items.count
        }

        var idsToDelete: [String] = []
        var importedItems: [VaultItem] = []

        for picked in items {
            if let result = await importSingleAsset(picked, into: folderId, vault: vault) {
                importedItems.append(result.item)
                if let originalID = result.originalID {
                    idsToDelete.append(originalID)
                }
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                importCurrent += 1
            }
        }

        vault.add(items: importedItems)

        try? await Task.sleep(nanoseconds: 350_000_000)

        withAnimation(.easeInOut(duration: 0.25)) {
            isImporting = false
        }

        if !idsToDelete.isEmpty {
            deleteOriginalAssets(with: idsToDelete)
        }
    }
}

struct FolderDetailView: View {
    let folder: VaultFolder
    @EnvironmentObject var vault: VaultStore
    @State private var selection: [PhotosPickerItem] = []
    @State private var previewConfig: VaultPreviewConfig? = nil
    @State private var isSelectionMode = false
    @State private var selectedItems: Set<UUID> = []
    @State private var movingItemIDs: Set<UUID>? = nil
    @State private var isImporting = false
    @State private var importCurrent = 0
    @State private var importTotal = 0
    @AppStorage("vaultSortOrder") private var sortOrderRaw = VaultSortOrder.oldest.rawValue

    private var sortOrder: VaultSortOrder {
        VaultSortOrder(rawValue: sortOrderRaw) ?? .oldest
    }

    private let columns = [
        GridItem(.adaptive(minimum: 110), spacing: 2)
    ]

    var folderItems: [VaultItem] {
        vault.items(in: folder.id, sortOrder: sortOrder)
    }

    var body: some View {
        ZStack {
            Group {
                if folderItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder")
                            .font(.system(size: 60))
                            .foregroundColor(.secondary)
                        Text("Folder is Empty")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("Tap + to import photos into this folder")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(Array(folderItems.enumerated()), id: \.element.id) { index, item in
                                thumbnailView(for: item)
                                    .aspectRatio(1, contentMode: .fill)
                                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                                    .clipped()
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if isSelectionMode {
                                            if selectedItems.contains(item.id) {
                                                selectedItems.remove(item.id)
                                            } else {
                                                selectedItems.insert(item.id)
                                            }
                                        } else {
                                            previewConfig = VaultPreviewConfig(items: folderItems, startIndex: index, isShuffle: false)
                                        }
                                    }
                                    .contextMenu {
                                        if !isSelectionMode && !isImporting {
                                            Button {
                                                movingItemIDs = [item.id]
                                            } label: {
                                                Label("Move to Folder...", systemImage: "folder")
                                            }

                                            Button(role: .destructive) {
                                                vault.remove(itemsToDelete: [item])
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .scrollDisabled(isImporting)
                }
            }
            .allowsHitTesting(!isImporting)

            if isImporting {
                ImportProgressPopup(
                    current: importCurrent,
                    total: importTotal
                )
                .zIndex(100)
            }
        }
        .navigationBarBackButtonHidden(isImporting)
        .navigationTitle(isSelectionMode ? "Selected (\(selectedItems.count))" : "\(folder.name)")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $previewConfig) { config in
            VaultGalleryPreviewView(
                items: config.items,
                initialIndex: config.startIndex,
                initialShuffle: config.isShuffle,
                vault: vault
            )
        }
        .sheet(item: Binding<MoveItemPayload?>(
            get: { movingItemIDs != nil ? MoveItemPayload(itemIDs: movingItemIDs!) : nil },
            set: { if $0 == nil { movingItemIDs = nil } }
        )) { payload in
            MoveToFolderSheet(
                itemIDs: payload.itemIDs,
                currentFolderId: folder.id,
                onDismiss: {
                    movingItemIDs = nil
                    if isSelectionMode {
                        isSelectionMode = false
                        selectedItems.removeAll()
                    }
                }
            )
            .environmentObject(vault)
        }
        .toolbar {
            if isSelectionMode {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        movingItemIDs = selectedItems
                    } label: {
                        Image(systemName: "folder")
                            .foregroundColor(selectedItems.isEmpty ? .secondary : .accentColor)
                    }
                    .disabled(selectedItems.isEmpty || isImporting)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        let itemsToDelete = folderItems.filter { selectedItems.contains($0.id) }
                        vault.remove(itemsToDelete: itemsToDelete)
                        withAnimation {
                            isSelectionMode = false
                            selectedItems.removeAll()
                        }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(selectedItems.isEmpty ? .secondary : .red)
                    }
                    .disabled(selectedItems.isEmpty || isImporting)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        withAnimation {
                            isSelectionMode = false
                            selectedItems.removeAll()
                        }
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .disabled(isImporting)
                }
            } else {
                if !folderItems.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Picker("Sort Order", selection: $sortOrderRaw) {
                                ForEach(VaultSortOrder.allCases) { order in
                                    Label(order.title, systemImage: order.icon)
                                        .tag(order.rawValue)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .disabled(isImporting)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            withAnimation {
                                isSelectionMode = true
                                selectedItems.removeAll()
                            }
                        } label: {
                            Image(systemName: "checkmark.circle")
                        }
                        .disabled(isImporting)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    PhotosPicker(
                        selection: $selection,
                        maxSelectionCount: nil,
                        matching: .any(of: [.images, .videos]),
                        photoLibrary: .shared()
                    ) {
                        Image(systemName: "plus")
                    }
                    .disabled(isImporting)
                    .onChange(of: selection) { oldValue, newValue in
                        guard !newValue.isEmpty else { return }
                        let itemsToImport = newValue
                        selection = []
                        Task {
                            await importAssets(itemsToImport)
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            previewConfig = nil
            movingItemIDs = nil
            isSelectionMode = false
            selectedItems.removeAll()
        }
    }

    @ViewBuilder
    private func thumbnailView(for item: VaultItem) -> some View {
        let url = vault.url(for: item)
        let ext = url.pathExtension.lowercased()
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                if ext == "jpg" || ext == "jpeg" || ext == "png" {
                    if let uiImage = UIImage(contentsOfFile: url.path) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        Rectangle().fill(Color.secondary.opacity(0.2))
                    }
                } else if ext == "mov" || ext == "mp4" {
                    Rectangle().fill(Color.secondary.opacity(0.2)).overlay(Image(systemName: "video").foregroundColor(.secondary))
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.2))
                }

                if ext == "mov" || ext == "mp4" {
                    Image(systemName: "play.circle.fill")
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                        .padding(6)
                }

                if isSelectionMode {
                    let isSelected = selectedItems.contains(item.id)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundColor(isSelected ? .blue : .white.opacity(0.8))
                        .shadow(radius: 2)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    @MainActor
    private func importAssets(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }

        withAnimation(.easeInOut(duration: 0.25)) {
            isImporting = true
            importCurrent = 0
            importTotal = items.count
        }

        var idsToDelete: [String] = []
        var importedItems: [VaultItem] = []

        for picked in items {
            if let result = await importSingleAsset(picked, into: folder.id, vault: vault) {
                importedItems.append(result.item)
                if let originalID = result.originalID {
                    idsToDelete.append(originalID)
                }
            }
            withAnimation(.easeInOut(duration: 0.2)) {
                importCurrent += 1
            }
        }

        vault.add(items: importedItems)

        try? await Task.sleep(nanoseconds: 350_000_000)

        withAnimation(.easeInOut(duration: 0.25)) {
            isImporting = false
        }

        if !idsToDelete.isEmpty {
            deleteOriginalAssets(with: idsToDelete)
        }
    }
}

struct VaultPreviewConfig: Identifiable {
    let id = UUID()
    let items: [VaultItem]
    let startIndex: Int
    let isShuffle: Bool
}

struct MoveItemPayload: Identifiable {
    var id: String { itemIDs.map { $0.uuidString }.joined(separator: ",") }
    let itemIDs: Set<UUID>
}

struct MoveToFolderSheet: View {
    let itemIDs: Set<UUID>
    let currentFolderId: UUID?
    let onDismiss: () -> Void
    @EnvironmentObject var vault: VaultStore
    @Environment(\.dismiss) var dismiss
    @State private var showCreateFolderAlert = false
    @State private var newFolderName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        vault.move(itemIDs: itemIDs, to: nil)
                        dismiss()
                        onDismiss()
                    } label: {
                        HStack {
                            Image(systemName: "tray.full")
                                .foregroundColor(.blue)
                                .font(.title3)
                                .frame(width: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("All Items (Unfiled)")
                                    .font(.body)
                                    .foregroundColor(.primary)
                                Text("\(vault.items(in: nil).count) items")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if currentFolderId == nil {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.blue)
                            }
                        }
                    }
                }

                Section("Folders") {
                    ForEach(vault.folders) { folder in
                        Button {
                            vault.move(itemIDs: itemIDs, to: folder.id)
                            dismiss()
                            onDismiss()
                        } label: {
                            HStack {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(.blue)
                                    .font(.title3)
                                    .frame(width: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.name)
                                        .font(.body)
                                        .foregroundColor(.primary)
                                    Text("\(vault.items(in: folder.id).count) items")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if currentFolderId == folder.id {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                    }

                    Button {
                        newFolderName = ""
                        showCreateFolderAlert = true
                    } label: {
                        Label("New Folder...", systemImage: "plus")
                            .foregroundColor(.blue)
                    }
                }
            }
            .navigationTitle("Move \(itemIDs.count) Item\(itemIDs.count == 1 ? "" : "s")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                        onDismiss()
                    }
                }
            }
            .alert("New Folder", isPresented: $showCreateFolderAlert) {
                TextField("Folder Name", text: $newFolderName)
                Button("Cancel", role: .cancel) { newFolderName = "" }
                Button("Create & Move") {
                    let folder = vault.createFolder(name: newFolderName)
                    vault.move(itemIDs: itemIDs, to: folder.id)
                    newFolderName = ""
                    dismiss()
                    onDismiss()
                }
            }
        }
    }
}

struct VaultGalleryPreviewView: View {
    let initialIndex: Int
    let initialShuffle: Bool
    @ObservedObject var vault: VaultStore
    @Environment(\.dismiss) var dismiss

    @State private var originalItems: [VaultItem]
    @State private var activeItems: [VaultItem]
    @State private var isShuffleMode: Bool
    @State private var currentItemID: UUID?
    @State private var anchoredItemID: UUID?
    @State private var isResizing = false
    @State private var showControls = true
    @State private var isZoomed = false

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(items: [VaultItem], initialIndex: Int = 0, initialShuffle: Bool = false, vault: VaultStore) {
        self.initialIndex = initialIndex
        self.initialShuffle = initialShuffle
        self.vault = vault
        _originalItems = State(initialValue: items)

        if initialShuffle {
            let shuffled = items.shuffled()
            _activeItems = State(initialValue: shuffled)
            _isShuffleMode = State(initialValue: true)
            _currentItemID = State(initialValue: shuffled.first?.id)
            _anchoredItemID = State(initialValue: shuffled.first?.id)
        } else {
            _activeItems = State(initialValue: items)
            _isShuffleMode = State(initialValue: false)
            let startID = (initialIndex >= 0 && initialIndex < items.count) ? items[initialIndex].id : items.first?.id
            _currentItemID = State(initialValue: startID)
            _anchoredItemID = State(initialValue: startID)
        }
    }

    private var currentIndexDisplay: Int {
        guard let id = currentItemID, let idx = activeItems.firstIndex(where: { $0.id == id }) else {
            return 1
        }
        return idx + 1
    }

    var body: some View {
        GeometryReader { screenGeo in
            let topPadding: CGFloat = verticalSizeClass == .compact
                ? (screenGeo.safeAreaInsets.top > 0 ? screenGeo.safeAreaInsets.top + 8 : 16)
                : (screenGeo.safeAreaInsets.top > 0 ? screenGeo.safeAreaInsets.top + 12 : 60)
            let horizontalPadding: CGFloat = verticalSizeClass == .compact
                ? max(max(screenGeo.safeAreaInsets.leading, screenGeo.safeAreaInsets.trailing), 24)
                : 16

            ZStack(alignment: .top) {
                Color.black

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(activeItems) { item in
                                VaultDetailView(item: item, vault: vault, isZoomed: $isZoomed)
                                    .frame(width: screenGeo.size.width, height: screenGeo.size.height)
                                    .id(item.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollDisabled(isZoomed)
                    .scrollPosition(id: $currentItemID)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls.toggle()
                        }
                    }
                    .onChange(of: screenGeo.size) { oldSize, newSize in
                        guard oldSize != .zero, oldSize != newSize else { return }
                        let targetID = anchoredItemID ?? currentItemID
                        isResizing = true
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            currentItemID = targetID
                        }
                        DispatchQueue.main.async {
                            if let targetID {
                                var scrollTx = Transaction()
                                scrollTx.disablesAnimations = true
                                withTransaction(scrollTx) {
                                    scrollProxy.scrollTo(targetID, anchor: .center)
                                    currentItemID = targetID
                                }
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                isResizing = false
                            }
                        }
                    }
                }

                if showControls {
                    ZStack {
                        HStack {
                            Button(action: {
                                dismiss()
                            }) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Color.primary)
                                    .padding(10)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)

                            Spacer()

                            HStack(spacing: 10) {
                                if activeItems.count > 1 {
                                    Button(action: {
                                        toggleShuffle()
                                    }) {
                                        Image(systemName: "shuffle")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(isShuffleMode ? Color.blue : Color.primary)
                                            .padding(10)
                                    }
                                    .buttonStyle(.glass)
                                    .buttonBorderShape(.circle)
                                    .contextMenu {
                                        if isShuffleMode {
                                            Button {
                                                reshuffle()
                                            } label: {
                                                Label("Reshuffle Order", systemImage: "arrow.triangle.2.circlepath")
                                            }
                                            Button {
                                                jumpToRandom()
                                            } label: {
                                                Label("Random Photo", systemImage: "dice")
                                            }
                                            Button {
                                                toggleShuffle()
                                            } label: {
                                                Label("Turn Off Shuffle", systemImage: "shuffle")
                                            }
                                        } else {
                                            Button {
                                                toggleShuffle()
                                            } label: {
                                                Label("Shuffle Order", systemImage: "shuffle")
                                            }
                                        }
                                    }
                                }

                                Button(role: .destructive, action: {
                                    deleteCurrentItem()
                                }) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.red)
                                        .padding(10)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.circle)
                            }
                        }

                        HStack(spacing: 6) {
                            if isShuffleMode {
                                Image(systemName: "shuffle")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.blue)
                            }
                            Text("\(currentIndexDisplay) of \(activeItems.count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.primary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: Capsule())
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, topPadding)
                    .transition(.opacity)
                }
            }
            .frame(width: screenGeo.size.width, height: screenGeo.size.height)
        }
        .ignoresSafeArea()
        .statusBarHidden(!showControls)
        .onChange(of: currentItemID) { _, newValue in
            guard !isResizing else { return }
            if let newValue {
                anchoredItemID = newValue
            }
            isZoomed = false
        }
    }

    private func toggleShuffle() {
        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
        withAnimation(.easeInOut(duration: 0.25)) {
            if isShuffleMode {
                isShuffleMode = false
                activeItems = originalItems
            } else {
                isShuffleMode = true
                shuffleItems()
            }
        }
    }

    private func reshuffle() {
        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
        withAnimation(.easeInOut(duration: 0.25)) {
            shuffleItems()
        }
    }

    private func jumpToRandom() {
        guard activeItems.count > 1 else { return }
        let impact = UIImpactFeedbackGenerator(style: .medium)
        impact.impactOccurred()
        let others = activeItems.filter { $0.id != currentItemID }
        if let pick = others.randomElement() {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentItemID = pick.id
            }
        }
    }

    private func shuffleItems() {
        guard let currentID = currentItemID,
              let currentItem = activeItems.first(where: { $0.id == currentID }) else {
            activeItems.shuffle()
            currentItemID = activeItems.first?.id
            return
        }
        var others = originalItems.filter { $0.id != currentID }
        others.shuffle()
        activeItems = [currentItem] + others
        currentItemID = currentID
    }

    private func deleteCurrentItem() {
        guard let currentID = currentItemID,
              let currentIndex = activeItems.firstIndex(where: { $0.id == currentID }) else { return }
        let itemToDelete = activeItems[currentIndex]

        vault.remove(itemsToDelete: [itemToDelete])

        let nextID: UUID?
        if activeItems.count <= 1 {
            nextID = nil
        } else if currentIndex < activeItems.count - 1 {
            nextID = activeItems[currentIndex + 1].id
        } else {
            nextID = activeItems[currentIndex - 1].id
        }

        activeItems.removeAll { $0.id == itemToDelete.id }
        originalItems.removeAll { $0.id == itemToDelete.id }

        if let next = nextID {
            anchoredItemID = next
            currentItemID = next
        } else {
            dismiss()
        }
    }
}

struct VaultDetailView: View {
    let item: VaultItem
    @ObservedObject var vault: VaultStore
    @Binding var isZoomed: Bool

    @State private var scale: CGFloat = 1.0
    @State private var baseScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let url = vault.url(for: item)
            let ext = url.pathExtension.lowercased()
            ZStack {
                if ext == "jpg" || ext == "jpeg" || ext == "png" {
                    if let uiImage = UIImage(contentsOfFile: url.path) {
                        imageContent(uiImage: uiImage, in: geo.size)
                    } else {
                        placeholderView
                    }
                } else if ext == "mov" || ext == "mp4" {
                    VideoPlayer(player: AVPlayer(url: url))
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                } else {
                    placeholderView
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
        }
        .onChange(of: isZoomed) { _, newValue in
            if !newValue && scale > 1.0 {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    scale = 1.0
                    baseScale = 1.0
                    offset = .zero
                    baseOffset = .zero
                }
            }
        }
    }

    @ViewBuilder
    private func imageContent(uiImage: UIImage, in size: CGSize) -> some View {
        let magnification = MagnificationGesture()
            .onChanged { value in
                let newScale = baseScale * value
                scale = min(max(newScale, 0.9), 5.0)
                isZoomed = scale > 1.05
            }
            .onEnded { _ in
                if scale <= 1.05 {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        scale = 1.0
                        baseScale = 1.0
                        offset = .zero
                        baseOffset = .zero
                        isZoomed = false
                    }
                } else {
                    baseScale = scale
                }
            }

        let panDrag = DragGesture(minimumDistance: isZoomed ? 10 : 10000)
            .onChanged { value in
                guard isZoomed else { return }
                let maxOffsetX = (size.width * (scale - 1)) / 2
                let maxOffsetY = (size.height * (scale - 1)) / 2
                let proposedX = baseOffset.width + value.translation.width
                let proposedY = baseOffset.height + value.translation.height
                offset = CGSize(
                    width: min(max(proposedX, -maxOffsetX), maxOffsetX),
                    height: min(max(proposedY, -maxOffsetY), maxOffsetY)
                )
            }
            .onEnded { _ in
                guard isZoomed else { return }
                baseOffset = offset
            }

        let doubleTap = TapGesture(count: 2)
            .onEnded {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    if scale > 1.05 {
                        scale = 1.0
                        baseScale = 1.0
                        offset = .zero
                        baseOffset = .zero
                        isZoomed = false
                    } else {
                        scale = 2.5
                        baseScale = 2.5
                        offset = .zero
                        baseOffset = .zero
                        isZoomed = true
                    }
                }
            }

        Image(uiImage: uiImage)
            .resizable()
            .scaledToFit()
            .scaleEffect(scale)
            .offset(offset)
            .gesture(magnification.simultaneously(with: panDrag))
            .highPriorityGesture(doubleTap)
            .frame(width: size.width, height: size.height, alignment: .center)
    }

    private var placeholderView: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 60))
                .foregroundColor(.gray)
            Text("Cannot load preview")
                .foregroundColor(.secondary)
        }
    }
}

#if DEBUG
#Preview {
    HiddenVaultView()
        .environmentObject(VaultStore())
}
#endif
