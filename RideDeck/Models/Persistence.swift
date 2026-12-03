import CoreData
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

    func records(vehicleID: UUID? = nil, during period: DateInterval? = nil) -> [RideRecord] {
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
        let objects = (try? PersistenceController.shared.context.fetch(request)) ?? []
        return objects.compactMap { object in
            guard let data = object.value(forKey: "payload") as? Data else { return nil }
            return try? decoder.decode(RideRecord.self, from: data)
        }
    }

    func add(record: RideRecord) {
        let context = PersistenceController.shared.context
        guard let data = try? encoder.encode(record),
              let entity = NSEntityDescription.entity(forEntityName: "RideRecordEntity", in: context) else { return }
        let object = NSManagedObject(entity: entity, insertInto: context)
        object.setValue(record.id.uuidString, forKey: "id")
        object.setValue(record.date, forKey: "date")
        object.setValue(record.vehicleID.uuidString, forKey: "vehicleID")
        object.setValue(data, forKey: "payload")
        PersistenceController.shared.save()
        NotificationCenter.default.post(name: .rideRecordsChanged, object: self)
    }

    func delete(recordID: UUID) {
        let context = PersistenceController.shared.context
        let request = NSFetchRequest<NSManagedObject>(entityName: "RideRecordEntity")
        request.predicate = NSPredicate(format: "id == %@", recordID.uuidString)
        if let objects = try? context.fetch(request) { objects.forEach(context.delete) }
        PersistenceController.shared.save()
        NotificationCenter.default.post(name: .rideRecordsChanged, object: self)
    }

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
