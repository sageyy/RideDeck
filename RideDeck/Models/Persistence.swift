import CoreData
import ImageIO
import UIKit

final class PersistenceController {
    static let shared = PersistenceController()

    let container: NSPersistentContainer

    private init() {
        container = NSPersistentContainer(name: "RideDeck")
        container.loadPersistentStores { _, error in
            if let error { NSLog("RideDeck Core Data 加载失败: \(error)") }
        }
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    var context: NSManagedObjectContext { container.viewContext }

    func save() {
        guard context.hasChanges else { return }
        do { try context.save() } catch { NSLog("RideDeck Core Data 保存失败: \(error)") }
    }
}

extension Notification.Name {
    static let rideRecordsChanged = Notification.Name("RideDeckRideRecordsChanged")
}

/// 车辆与骑行记录的本地仓储：实体只保存 id/日期/二进制 JSON，解码后给 UI 使用强类型模型。
final class RideStore {
    static let shared = RideStore()

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: 车辆

    func vehicles() -> [Vehicle] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "VehicleEntity")
        let objects = (try? PersistenceController.shared.context.fetch(request)) ?? []
        return objects.compactMap { object in
            guard let data = object.value(forKey: "payload") as? Data else { return nil }
            return try? decoder.decode(Vehicle.self, from: data)
        }
    }

    func save(vehicles: [Vehicle]) {
        let context = PersistenceController.shared.context
        let request = NSFetchRequest<NSFetchRequestResult>(entityName: "VehicleEntity")
        let delete = NSBatchDeleteRequest(fetchRequest: request)
        _ = try? context.execute(delete)
        context.reset()
        guard let entity = NSEntityDescription.entity(forEntityName: "VehicleEntity", in: context) else { return }
        for vehicle in vehicles {
            guard let data = try? encoder.encode(vehicle) else { continue }
            let object = NSManagedObject(entity: entity, insertInto: context)
            object.setValue(vehicle.id.uuidString, forKey: "id")
            object.setValue(data, forKey: "payload")
        }
        PersistenceController.shared.save()
    }

    // MARK: 骑行记录

    func records(vehicleID: UUID? = nil, during period: DateInterval? = nil, limit: Int = 0) -> [RideRecord] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "RideRecordEntity")
        var conditions: [NSPredicate] = []
        if let vehicleID {
            conditions.append(NSPredicate(format: "vehicleID == %@", vehicleID.uuidString))
        }
        if let period {
            conditions.append(NSPredicate(format: "date >= %@ AND date < %@", period.start as NSDate, period.end as NSDate))
        }
        if !conditions.isEmpty { request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: conditions) }
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
        request.fetchLimit = limit
        let objects = (try? PersistenceController.shared.context.fetch(request)) ?? []
        return objects.compactMap { object in
            guard let data = object.value(forKey: "payload") as? Data else { return nil }
            return try? decoder.decode(RideRecord.self, from: data)
        }
    }

    private func request(for id: UUID) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "RideRecordEntity")
        request.predicate = NSPredicate(format: "id == %@", id.uuidString)
        request.fetchLimit = 1
        return request
    }

    func containsRecord(_ id: UUID) -> Bool {
        (try? PersistenceController.shared.context.count(for: request(for: id))) == 1
    }

    /// 用稳定的骑行 ID 写入，允许恢复重试和修改标记，不会插入重复记录。
    @discardableResult
    func save(record: RideRecord) -> Bool {
        let context = PersistenceController.shared.context
        do {
            let data = try encoder.encode(record)
            guard let entity = NSEntityDescription.entity(forEntityName: "RideRecordEntity", in: context) else { return false }
            let existing = try context.fetch(request(for: record.id)).first
            let object = existing ?? NSManagedObject(entity: entity, insertInto: context)
            object.setValue(record.id.uuidString, forKey: "id")
            object.setValue(record.date, forKey: "date")
            object.setValue(record.vehicleID.uuidString, forKey: "vehicleID")
            object.setValue(data, forKey: "payload")
            try context.save()
            NotificationCenter.default.post(name: .rideRecordsChanged, object: self)
            return true
        } catch {
            context.rollback()
            NSLog("RideDeck 骑行保存失败: \(error)")
            return false
        }
    }

    /// 批量删除：一次事务保存，失败时回滚且不通知列表刷新。
    @discardableResult
    func delete(recordIDs: [UUID]) -> Int {
        let ids = Array(Set(recordIDs)).map(\.uuidString)
        guard !ids.isEmpty else { return 0 }
        let context = PersistenceController.shared.context
        let request = NSFetchRequest<NSManagedObject>(entityName: "RideRecordEntity")
        request.predicate = NSPredicate(format: "id IN %@", ids)
        do {
            let objects = try context.fetch(request)
            guard !objects.isEmpty else { return 0 }
            objects.forEach(context.delete)
            try context.save()
            NotificationCenter.default.post(name: .rideRecordsChanged, object: self)
            return objects.count
        } catch {
            context.rollback()
            NSLog("RideDeck 骑行记录删除失败: \(error)")
            return 0
        }
    }

    @discardableResult
    func delete(recordID: UUID) -> Int { delete(recordIDs: [recordID]) }

    // MARK: 车辆图片（本地文件，不依赖网络）

    private var imageDirectory: URL? {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("VehicleImages", isDirectory: true)
        if let url, !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    func imageURL(for fileName: String?) -> URL? {
        guard let fileName, let directory = imageDirectory else { return nil }
        let url = directory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 页面只保留显示尺寸的位图，不改动已保存的照片。
    func vehicleThumbnail(for fileName: String?, maxPixelSize: Int) -> UIImage? {
        guard maxPixelSize > 0, let url = imageURL(for: fileName),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    @discardableResult
    func storeImage(_ image: UIImage, for vehicleID: UUID) -> String? {
        guard let directory = imageDirectory else { return nil }
        let name = vehicleID.uuidString + ".png"
        guard let data = image.pngData() else { return nil }
        do {
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            return name
        } catch { NSLog("RideDeck 车辆图片保存失败: \(error)"); return nil }
    }

    func removeImage(fileName: String?) {
        guard let url = imageURL(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
