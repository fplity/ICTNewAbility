package ict_new_ability.report

import std.collection.*
import std.sort.sort
import ict_new_ability.model.*
import ict_new_ability.service.Campus

class BuildingTotals {
    let name: String
    var total: Int64 = 0
    var faults: Int64 = 0

    init(name: String) {
        this.name = name
    }
}

public class Summary {
    public let byBuilding = ArrayList<Array<String>>()
    public let byOrderStatus = ArrayList<Array<String>>()
    public let byDevice = ArrayList<Array<String>>()
    public let withoutOpenOrder = ArrayList<Device>()
    public var faults: Int64 = 0
    public var offline: Int64 = 0
    public var totalOrders: Int64 = 0
    public var openOrders: Int64 = 0

    public init() {}
}

public func summarize(campus: Campus): Summary {
    let result = Summary()
    let ordersByStatus = HashMap<String, Int64>()
    let ordersByDevice = HashMap<Int64, Int64>()
    let devicesWithOpenOrders = HashSet<Int64>()
    campus.forEachOrder({ order =>
        let status = order.status.toString()
        ordersByStatus[status] = (ordersByStatus.get(status) ?? 0) + 1
        ordersByDevice[order.deviceId] = (ordersByDevice.get(order.deviceId) ?? 0) + 1
        result.totalOrders++
        if (order.status.isOpen()) {
            result.openOrders++
            devicesWithOpenOrders.add(order.deviceId)
        }
    })
    for (status in orderStatuses) {
        let name = status.toString()
        result.byOrderStatus.add([name, (ordersByStatus.get(name) ?? 0).toString()])
    }

    let buildingsByName = HashMap<String, BuildingTotals>()
    let buildingTotals = ArrayList<BuildingTotals>()
    for (building in buildings) {
        let name = building.toString()
        let totals = BuildingTotals(name)
        buildingsByName[name] = totals
        buildingTotals.add(totals)
    }

    campus.forEachDevice({ device =>
        let totals = buildingsByName[device.building.toString()]
        totals.total++
        if (device.status.isFault()) {
            totals.faults++
            result.faults++
        } else if (device.status.isAbnormal()) {
            result.offline++
        }
        if (device.status.isAbnormal() && !devicesWithOpenOrders.contains(device.id)) {
            result.withoutOpenOrder.add(device)
        }
        result.byDevice.add([device.id.toString(), device.name, (ordersByDevice.get(device.id) ?? 0).toString()])
    })
    sort(buildingTotals, lessThan: { left: BuildingTotals, right: BuildingTotals =>
        left.faults > right.faults
    }, stable: true)

    for (totals in buildingTotals) {
        result.byBuilding.add([totals.name, totals.total.toString(), totals.faults.toString()])
    }
    return result
}
