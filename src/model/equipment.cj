package ict_new_ability.model

import std.convert.*

public const deviceIdMin: Int64 = 1
public const deviceIdMax: Int64 = 999999

public class BusinessException <: Exception {
    public init(message: String) {
        super(message)
    }
}

public enum DeviceType <: ToString {
    | DoorAccess | Camera | Sensor | Broadcast

    public func toString(): String {
        match (this) {
            case DoorAccess => "门禁"
            case Camera => "摄像头"
            case Sensor => "温湿度传感器"
            case Broadcast => "广播设备"
        }
    }
}

public enum Building <: ToString {
    | Teaching | Laboratory | Library | Dormitory | Administration | Gymnasium

    public func toString(): String {
        match (this) {
            case Teaching => "教学楼"
            case Laboratory => "实验楼"
            case Library => "图书馆"
            case Dormitory => "宿舍楼"
            case Administration => "行政楼"
            case Gymnasium => "体育馆"
        }
    }
}

public enum DeviceStatus <: ToString {
    | Normal | Fault | Offline

    public func toString(): String {
        match (this) {
            case Normal => "正常"
            case Fault => "故障"
            case Offline => "离线"
        }
    }

    public func isFault(): Bool {
        match (this) {
            case Fault => true
            case _ => false
        }
    }

    public func isAbnormal(): Bool {
        match (this) {
            case Normal => false
            case _ => true
        }
    }
}

public enum OrderStatus <: ToString {
    | Pending | InProgress | Completed | Cancelled

    public func toString(): String {
        match (this) {
            case Pending => "待处理"
            case InProgress => "处理中"
            case Completed => "已完结"
            case Cancelled => "已作废"
        }
    }

    public func isOpen(): Bool {
        match (this) {
            case Pending | InProgress => true
            case _ => false
        }
    }

    public func isCompleted(): Bool {
        match (this) {
            case Completed => true
            case _ => false
        }
    }
}

public let deviceTypes: Array<DeviceType> = [DoorAccess, Camera, Sensor, Broadcast]
public let buildings: Array<Building> = [Teaching, Laboratory, Library, Dormitory, Administration, Gymnasium]
public let deviceStatuses: Array<DeviceStatus> = [Normal, Fault, Offline]
public let orderStatuses: Array<OrderStatus> = [Pending, InProgress, Completed, Cancelled]

public func findChoice<T>(text: String, choices: Array<T>): Option<T> where T <: ToString {
    for (choice in choices) {
        if (choice.toString() == text) {
            return Some(choice)
        }
    }
    return None
}

public func parseDeviceId(text: String): Option<Int64> {
    if (let Some(id) <- Int64.tryParse(text)) {
        if (id >= deviceIdMin && id <= deviceIdMax) {
            return Some(id)
        }
    }
    return None
}

public func validDate(text: String): Bool {
    let chars = text.toRuneArray()
    if (chars.size != 10) {
        return false
    }
    for (i in 0..chars.size) {
        if (i == 4 || i == 7) {
            if (chars[i] != r'-') {
                return false
            }
        } else if (chars[i] < r'0' || chars[i] > r'9') {
            return false
        }
    }
    let parts = text.split("-")
    let year = Int64.tryParse(parts[0]) ?? 0
    let month = Int64.tryParse(parts[1]) ?? 0
    let day = Int64.tryParse(parts[2]) ?? 0
    if (year == 0 || month < 1 || month > 12 || day < 1) {
        return false
    }
    let leap = year % 400 == 0 || (year % 4 == 0 && year % 100 != 0)
    let days: Array<Int64> = [31, if (leap) { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    return day <= days[month - 1]
}

public struct Device {
    public let id: Int64
    public let name: String
    public let kind: DeviceType
    public let building: Building
    public let status: DeviceStatus
    public let installedOn: String

    public init(id: Int64, name: String, kind: DeviceType, building: Building, status: DeviceStatus,
        installedOn: String) {
        this.id = id
        this.name = name
        this.kind = kind
        this.building = building
        this.status = status
        this.installedOn = installedOn
    }
}

public struct WorkOrder {
    public let id: String
    public let deviceId: Int64
    public let description: String
    public let reporter: String
    public let status: OrderStatus

    public init(id: String, deviceId: Int64, description: String, reporter: String, status: OrderStatus) {
        this.id = id
        this.deviceId = deviceId
        this.description = description
        this.reporter = reporter
        this.status = status
    }
}
