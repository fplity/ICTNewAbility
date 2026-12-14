package ict_new_ability.storage

import std.collection.*
import std.fs.*
import std.io.*
import std.time.*
import ict_new_ability.model.*
import ict_new_ability.service.Campus

const deviceHeader = "id,name,type,building,status,installed_date"
const orderHeader = "id,device_id,description,reporter,status"

// 文件可能被表格软件修改。缺失与空文件是两种不同的状态。
private type CsvStamp = (Int64, Option<DateTime>)
private let missingStamp: CsvStamp = (0, None)

private func fileStamp(path: String, label: String): CsvStamp {
    return withFileError("检查", label, { =>
        if (!exists(path)) {
            return missingStamp
        }
        let info = FileInfo(path)
        if (!info.isRegular()) {
            throw DataFileException("${label} 路径 ${path} 需要是普通文件，请检查后重试。")
        }
        return (info.size, Some(info.lastModificationTime))
    })
}

private func checkStamp(path: String, label: String, expected: CsvStamp): Unit {
    if (fileStamp(path, label) != expected) {
        throw DataFileException("${label} 在导入后已发生变化，请先用菜单 11 重新导入，再重试本次操作。")
    }
}

public class DataFileException <: IOException {
    public init(message: String) {
        super(message)
    }
}

private func withFileError<T>(action: String, subject: String, operation: () -> T): T {
    try {
        return operation()
    } catch (error: DataFileException) {
        throw error
    } catch (_: ContentFormatException) {
        throw DataFileException("${subject} 包含无法识别的字符，请另存为 UTF-8 编码后重试。")
    } catch (error: IOException) {
        // std.fs 的异常只提供系统消息，未识别的错误统一使用中文说明。
        let detail = error.message
        if (detail.contains("being used by another process") || detail.contains("another process has locked") ||
            (detail.contains("另一个进程") && (detail.contains("使用") || detail.contains("锁定")))) {
            throw DataFileException("${subject} 正被其他程序占用，请关闭后重试。")
        }
        let advice = if (detail.contains("Access is denied") || detail.contains("Permission denied") ||
            detail.contains("拒绝访问") || detail.contains("权限不足")) {
            "请检查访问权限后重试。"
        } else if (detail.contains("not enough space") || detail.contains("No space left") || detail.contains("磁盘空间不足")) {
            "磁盘空间不足，请释放空间后重试。"
        } else {
            "请检查路径、访问权限及磁盘空间后重试。"
        }
        throw DataFileException("无法${action}${subject}。${advice}")
    }
}

public class ImportStats {
    public let fileName: String
    public let issues = ArrayList<String>()
    public var imported: Int64 = 0
    public var missing: Bool = false

    public init(fileName: String) {
        this.fileName = fileName
    }
}

public struct ImportResult {
    public let campus: Campus
    public let devices: ImportStats
    public let orders: ImportStats

    public init(campus: Campus, devices: ImportStats, orders: ImportStats) {
        this.campus = campus
        this.devices = devices
        this.orders = orders
    }
}

public class CsvStore {
    private let directory: String
    private var deviceStamp = missingStamp
    private var orderStamp = missingStamp
    private var keepOriginals = false

    public init(directory: String) {
        this.directory = directory
    }

    public func withSession<T>(action: () -> T): T {
        withFileError("准备", "数据目录（${directory}）", { =>
            if (!exists(directory)) {
                Directory.create(directory, recursive: true)
            } else if (FileInfo(directory).isRegular()) {
                throw DataFileException("数据路径 ${directory} 需要是目录，请检查后重试。")
            }
        })
        let lock = directory + "/.session.lock"
        withFileError("锁定", "数据目录（${directory}）", { =>
            try {
                Directory.create(lock)
            } catch (error: IOException) {
                if (exists(lock)) {
                    throw DataFileException("数据目录已被使用。若上次异常退出，请确认其他实例已关闭后清理 ${lock}。")
                }
                throw error
            }
        })
        try {
            return action()
        } finally {
            withFileError("清理", "数据目录锁（${lock}）", { => remove(lock) })
        }
    }

    public func load(): ImportResult {
        let deviceVersion = fileStamp(directory + "/device.csv", "设备 CSV")
        let orderVersion = fileStamp(directory + "/workorder.csv", "工单 CSV")
        let campus = Campus()
        let devices = readRecords("device.csv", "设备 CSV", deviceHeader, 6, { fields =>
            let id = parseDeviceId(fields[0]) ?? throw BusinessException(
                "设备 ID 无效，范围为 ${deviceIdMin} 到 ${deviceIdMax}。")
            let kind = findChoice(fields[2], deviceTypes) ?? throw BusinessException("设备类型非法。")
            let building = findChoice(fields[3], buildings) ?? throw BusinessException("安装楼栋非法。")
            let status = findChoice(fields[4], deviceStatuses) ?? throw BusinessException("设备状态非法。")
            campus.addDevice(Device(id, fields[1], kind, building, status, fields[5]))
        })
        let orders = readRecords("workorder.csv", "工单 CSV", orderHeader, 5, { fields =>
            let deviceId = parseDeviceId(fields[1]) ?? throw BusinessException("关联设备 ID 无效。")
            let status = findChoice(fields[4], orderStatuses) ?? throw BusinessException("工单状态非法。")
            campus.addOrder(WorkOrder(fields[0], deviceId, fields[2], fields[3], status))
        })
        if (fileStamp(directory + "/device.csv", "设备 CSV") != deviceVersion ||
            fileStamp(directory + "/workorder.csv", "工单 CSV") != orderVersion) {
            throw DataFileException("导入期间 CSV 已发生变化，请等待文件保存完毕后重新导入。")
        }
        // 两份文件都读取成功才切换版本，重载失败时保留上次会话的数据和备份策略。
        deviceStamp = deviceVersion
        orderStamp = orderVersion
        keepOriginals = !devices.issues.isEmpty() || !orders.issues.isEmpty()
        return ImportResult(campus, devices, orders)
    }

    private func readRecords(name: String, label: String, header: String, fieldCount: Int64,
        accept: (ArrayList<String>) -> Unit): ImportStats {
        let stats = ImportStats(name)
        let path = directory + "/" + name
        withFileError("读取", label, { =>
            if (!exists(path)) {
                stats.missing = true
                return
            }
            try (file = File(path, OpenMode.Read)) {
                let reader = StringReader(file)
                let actualHeader = reader.readln() ?? ""
                if (actualHeader.trimStart("\u{FEFF}").trimAscii() != header) {
                    throw DataFileException("${name} 表头不匹配，预期：${header}")
                }
                var lineNumber: Int64 = 1
                for (line in reader.lines()) {
                    lineNumber++
                    try {
                        let fields = csvFields(line)
                        if (fields.size != fieldCount) {
                            throw BusinessException("应有 ${fieldCount} 列，实际为 ${fields.size} 列。")
                        }
                        for (field in fields) {
                            if (field.isEmpty()) {
                                throw BusinessException("必填字段缺失。")
                            }
                        }
                        accept(fields)
                        stats.imported++
                    } catch (error: BusinessException) {
                        stats.issues.add("${name} 第 ${lineNumber} 行：${error.message}")
                    }
                }
            }
        })
        return stats
    }

    public func save(campus: Campus): Option<String> {
        // 先排除已知冲突，避免写出整份暂存文件。替换前再检查写入期间的变化。
        checkStamp(directory + "/device.csv", "设备 CSV", deviceStamp)
        checkStamp(directory + "/workorder.csv", "工单 CSV", orderStamp)
        let temporary = withFileError("创建", "数据暂存或备份目录", { =>
            let parent = if (keepOriginals) { directory + "/backups" } else { directory }
            if (!exists(parent)) {
                Directory.create(parent, recursive: true)
            }
            return Directory.createTemp(parent).toString()
        })
        let devices = CsvReplacement(directory, temporary, "device.csv", "设备 CSV")
        let orders = CsvReplacement(directory, temporary, "workorder.csv", "工单 CSV")
        try {
            withFileError("写入", "设备 CSV 临时文件", { =>
                try (file = File(devices.staged, OpenMode.Write)) {
                    file.write((deviceHeader + "\n").toArray())
                    campus.forEachDevice({ device =>
                        file.write(csvLine([device.id.toString(), device.name, device.kind.toString(),
                            device.building.toString(), device.status.toString(), device.installedOn]).toArray())
                    })
                }
            })
            withFileError("写入", "工单 CSV 临时文件", { =>
                try (file = File(orders.staged, OpenMode.Write)) {
                    file.write((orderHeader + "\n").toArray())
                    campus.forEachOrder({ order =>
                        file.write(csvLine([order.id, order.deviceId.toString(), order.description, order.reporter,
                            order.status.toString()]).toArray())
                    })
                }
            })
            devices.commit(deviceStamp)
            orders.commit(orderStamp)
            let newDeviceStamp = fileStamp(directory + "/device.csv", "设备 CSV")
            let newOrderStamp = fileStamp(directory + "/workorder.csv", "工单 CSV")
            deviceStamp = newDeviceStamp
            orderStamp = newOrderStamp
        } catch (error: DataFileException) {
            let orderRestored = orders.rollback()
            let deviceRestored = devices.rollback()
            if (!orderRestored || !deviceRestored) {
                throw DataFileException("保存失败，部分备份未能恢复，备份保留在 ${temporary}。${error.message}")
            }
            cleanup(temporary, devices, orders)
            throw error
        }
        if (keepOriginals) {
            keepOriginals = false
            return Some(temporary)
        }
        cleanup(temporary, devices, orders)
        return None
    }

    private func cleanup(temporary: String, devices: CsvReplacement, orders: CsvReplacement): Unit {
        try {
            withFileError("清理", "临时目录（${temporary}）", { =>
                devices.cleanup()
                orders.cleanup()
                remove(temporary)
            })
        } catch (error: DataFileException) {
            println("【提示】${error.message}")
        }
    }

    public func logAlerts(devices: ArrayList<Device>): Unit {
        if (devices.isEmpty()) {
            return
        }
        let timestamp = DateTime.now().toString()
        withFileError("追加", "告警日志（alert.log）", { =>
            try (file = File(directory + "/alert.log", OpenMode.Append)) {
                for (device in devices) {
                    file.write("[${timestamp}] 设备 ${device.id} ${device.name} | ${device.building.toString()} | ${device.status.toString()}\n".toArray())
                }
            }
        })
    }

    public func logDeletion(id: Int64, name: String, removedOrders: Int64): Unit {
        let timestamp = DateTime.now().toString()
        withFileError("追加", "删除日志（operation.log）", { =>
            try (file = File(directory + "/operation.log", OpenMode.Append)) {
                file.write("[${timestamp}] 删除设备 ${id} ${name}，移除已结束工单 ${removedOrders} 张。\n".toArray())
            }
        })
    }
}

// 先保留旧文件。两份 CSV 都替换成功后，再根据清洗结果决定是否保留原件。
class CsvReplacement {
    private let target: String
    private let backup: String
    private let label: String
    let staged: String
    private var movedOriginal = false
    private var installed = false

    init(directory: String, temporary: String, name: String, label: String) {
        target = directory + "/" + name
        backup = temporary + "/" + name + ".bak"
        staged = temporary + "/" + name
        this.label = label
    }

    func commit(expected: CsvStamp): Unit {
        withFileError("替换", label, { =>
            checkStamp(target, label, expected)
            if (expected != missingStamp) {
                rename(target, to: backup)
                movedOriginal = true
            }
            rename(staged, to: target)
            installed = true
        })
    }

    func rollback(): Bool {
        try {
            if (installed) {
                remove(target)
            }
            if (movedOriginal) {
                rename(backup, to: target)
            }
            return true
        } catch (_: IOException) {
            return false
        }
    }

    func cleanup(): Unit {
        removeIfExists(staged)
        removeIfExists(backup)
    }
}
