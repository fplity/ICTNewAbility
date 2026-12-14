package ict_new_ability.service

import std.collection.*
import std.sort.sort
import ict_new_ability.model.*

public class Campus {
    private let devices: HashMap<Int64, Device>
    private let orders: ArrayList<WorkOrder>
    private let orderPositions: HashMap<String, Int64>
    // 只缓存编号。修改状态或楼栋后，仍从索引读取最新设备。
    private var sortedIds: ?Array<Int64> = None

    public init() {
        devices = HashMap<Int64, Device>()
        orders = ArrayList<WorkOrder>()
        orderPositions = HashMap<String, Int64>()
    }

    private init(source: Campus) {
        devices = source.devices.clone()
        orders = source.orders.clone()
        orderPositions = source.orderPositions.clone()
        sortedIds = source.sortedIds
    }

    public func snapshot(): Campus {
        return Campus(this)
    }

    public func hasDevices(): Bool {
        return !devices.isEmpty()
    }

    public func forEachDevice(visit: (Device) -> Unit): Unit {
        if (sortedIds.isNone()) {
            let ids = devices.keys().toArray()
            sort(ids)
            sortedIds = Some(ids)
        }
        for (id in sortedIds.getOrThrow()) {
            visit(devices[id])
        }
    }

    public func listDevices(filter!: (Device) -> Bool = { _ => true }): ArrayList<Device> {
        let result = ArrayList<Device>()
        forEachDevice({ device =>
            if (filter(device)) {
                result.add(device)
            }
        })
        return result
    }

    public func forEachOrder(visit: (WorkOrder) -> Unit): Unit {
        for (order in orders) {
            visit(order)
        }
    }

    public func listOrders(): ArrayList<WorkOrder> {
        return orders.clone()
    }

    public func hasDevice(id: Int64): Bool {
        return devices.contains(id)
    }

    public func hasOrder(id: String): Bool {
        return orderPositions.contains(id)
    }

    public func requireDevice(id: Int64): Device {
        if (let Some(device) <- devices.get(id)) {
            return device
        }
        throw BusinessException("设备 ${id} 不存在。")
    }

    private func orderIndex(id: String): Int64 {
        return orderPositions.get(id) ?? throw BusinessException("工单 ${id} 不存在。")
    }

    public func requireOrder(id: String): WorkOrder {
        return orders[orderIndex(id)]
    }

    public func addDevice(device: Device): Unit {
        if (device.id < deviceIdMin || device.id > deviceIdMax) {
            throw BusinessException("设备 ID 必须在 ${deviceIdMin} 到 ${deviceIdMax} 之间。")
        }
        if (hasDevice(device.id)) {
            throw BusinessException("设备 ID ${device.id} 重复。")
        }
        if (device.name.isEmpty()) {
            throw BusinessException("设备名称缺失。")
        }
        if (!validDate(device.installedOn)) {
            throw BusinessException("安装日期无效，需要有效的 YYYY-MM-DD 日期。")
        }
        devices[device.id] = device
        sortedIds = None
    }

    public func changeDevice(id: Int64, status: DeviceStatus, building: Building): Unit {
        let old = requireDevice(id)
        devices[id] = Device(id, old.name, old.kind, building, status, old.installedOn)
    }

    public func deleteDevice(id: Int64): Int64 {
        requireDevice(id)
        for (order in orders) {
            if (order.deviceId == id && order.status.isOpen()) {
                throw BusinessException("设备 ${id} 仍有关联的未完结工单 ${order.id}，禁止删除。")
            }
        }

        // 导入要求每张工单都能找到设备，删除时一并移除已结束的关联工单。
        let before = orders.size
        orders.removeIf({ order => order.deviceId == id })
        if (orders.size != before) {
            orderPositions.clear()
            indexOrdersFrom(0)
        }
        devices.remove(id)
        sortedIds = None
        return before - orders.size
    }

    public func addOrder(order: WorkOrder): Unit {
        if (order.id.isEmpty() || order.description.isEmpty() || order.reporter.isEmpty()) {
            throw BusinessException("工单 ID、故障描述和上报人不能为空。")
        }
        if (hasOrder(order.id)) {
            throw BusinessException("工单 ID ${order.id} 重复。")
        }
        if (!hasDevice(order.deviceId)) {
            throw BusinessException("关联设备 ${order.deviceId} 不存在。")
        }
        orderPositions[order.id] = orders.size
        orders.add(order)
    }

    public func changeOrderStatus(id: String, status: OrderStatus): Unit {
        let index = orderIndex(id)
        let old = orders[index]
        if (status.isCompleted() && !old.status.isCompleted()) {
            let device = requireDevice(old.deviceId)
            changeDevice(device.id, Normal, device.building)
        }
        orders[index] = WorkOrder(id, old.deviceId, old.description, old.reporter, status)
    }

    public func changeOrderDetails(id: String, description: String, reporter: String): Unit {
        if (description.isEmpty() || reporter.isEmpty()) {
            throw BusinessException("故障描述和上报人不能为空。")
        }
        let index = orderIndex(id)
        let old = orders[index]
        orders[index] = WorkOrder(id, old.deviceId, description, reporter, old.status)
    }

    public func deleteOrder(id: String): Unit {
        let index = orderIndex(id)
        orders.remove(at: index)
        orderPositions.remove(id)
        indexOrdersFrom(index)
    }

    // 保留 CSV 中的工单顺序，删除后仅更新发生位移的下标。
    private func indexOrdersFrom(start: Int64): Unit {
        for (index in start..orders.size) {
            orderPositions[orders[index].id] = index
        }
    }
}
