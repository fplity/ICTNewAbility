package ict_new_ability.cli

import std.collection.ArrayList
import ict_new_ability.model.*
import ict_new_ability.report.summarize
import ict_new_ability.service.Campus
import ict_new_ability.storage.*

func printMainMenu(): Unit {
    let rows = ArrayList<Array<String>>([
        ["设备管理", "1", "录入设备"],
        ["", "2", "删除设备"],
        ["", "3", "修改设备"],
        ["", "4", "组合查询设备"],
        ["工单管理", "5", "登记工单"],
        ["", "6", "变更工单状态"],
        ["", "7", "查询工单"],
        ["", "8", "修改工单详情"],
        ["", "9", "删除工单"],
        ["数据管理", "10", "导出 CSV"],
        ["", "11", "重新导入 CSV"],
        ["", "12", "筛查异常并写入告警日志"],
        ["", "13", "查看统计报表"],
        ["系统", "0", "退出系统"]
    ])
    println()
    printTable(["分类", "编号", "功能"], rows, sectionBorders: true)
}

func printDevices(devices: ArrayList<Device>): Unit {
    let rows = ArrayList<Array<String>>()
    for (device in devices) {
        rows.add([device.id.toString(), device.name, device.kind.toString(), device.building.toString(),
            device.status.toString(), device.installedOn])
    }
    printTable(["设备 ID", "名称", "类型", "楼栋", "状态", "安装日期"], rows)
}

func printOrders(orders: ArrayList<WorkOrder>): Unit {
    let rows = ArrayList<Array<String>>()
    for (order in orders) {
        rows.add([order.id, order.deviceId.toString(), order.description, order.reporter,
            order.status.toString()])
    }
    printTable(["工单 ID", "设备 ID", "故障描述", "上报人", "状态"], rows)
}

public func printImport(result: ImportResult): Unit {
    for (stats in [result.devices, result.orders]) {
        if (stats.missing) {
            println("【提示】未找到 ${stats.fileName}，按空数据处理。")
        } else if (stats.issues.isEmpty()) {
            println("【成功】已从 ${stats.fileName} 导入 ${stats.imported} 条记录。")
        } else {
            println("【提示】已从 ${stats.fileName} 导入 ${stats.imported} 条记录，跳过 ${stats.issues.size} 条无效记录。")
        }
        for (issue in stats.issues) {
            println("  ${issue}")
        }
    }
}

public func printReport(campus: Campus): Unit {
    let summary = summarize(campus)
    println("\n===== 智慧校园设备运维统计报表 =====")
    let normal = summary.byDevice.size - summary.faults - summary.offline
    println("设备 ${summary.byDevice.size} 台（正常 ${normal}，故障 ${summary.faults}，离线 ${summary.offline}）")
    println("工单 ${summary.totalOrders} 张（未完结 ${summary.openOrders}）")
    if (!summary.withoutOpenOrder.isEmpty()) {
        println("\n【提示】以下 ${summary.withoutOpenOrder.size} 台异常设备没有待处理或处理中的工单。")
        printDevices(summary.withoutOpenOrder)
    }
    println("\n按楼栋统计（故障数降序）")
    printTable(["楼栋", "设备总数", "故障设备数"], summary.byBuilding)
    println("\n按工单状态统计")
    printTable(["工单状态", "工单数"], summary.byOrderStatus)
    println("\n按设备统计工单")
    printTable(["设备 ID", "设备名称", "工单数"], summary.byDevice)
    println("【成功】统计报表已生成。")
}

private func columnWidth(text: String): Int64 {
    var width: Int64 = 0
    for (rune in text.toRuneArray()) {
        let wide = (rune >= r'\u{2E80}' && rune <= r'\u{A4CF}') ||
            (rune >= r'\u{AC00}' && rune <= r'\u{D7AF}') ||
            (rune >= r'\u{F900}' && rune <= r'\u{FAFF}') ||
            (rune >= r'\u{FF01}' && rune <= r'\u{FF60}') ||
            (rune >= r'\u{1F300}' && rune <= r'\u{1FAFF}') ||
            (rune >= r'\u{20000}' && rune <= r'\u{3FFFD}')
        width += if (wide) { 2 } else { 1 }
    }
    return width
}

private func printRow(cells: Array<String>, widths: Array<Int64>): Unit {
    let row = StringBuilder()
    row.append("|")
    for (index in 0..cells.size) {
        let cell = cells[index]
        row.append(" ")
        row.append(cell)
        row.append(String(Array<Rune>(widths[index] - columnWidth(cell), repeat: r' ')))
        row.append(" |")
    }
    println(row.toString())
}

private func printTable(headers: Array<String>, rows: ArrayList<Array<String>>,
    sectionBorders!: Bool = false): Unit {
    let widths = Array<Int64>(headers.size, { index => columnWidth(headers[index]) })
    for (row in rows) {
        for (index in 0..headers.size) {
            let width = columnWidth(row[index])
            if (width > widths[index]) {
                widths[index] = width
            }
        }
    }
    let border = StringBuilder()
    if (sectionBorders) {
        border.append("+")
        for (width in widths) {
            border.append(String(Array<Rune>(width + 2, repeat: r'-')))
            border.append("+")
        }
        println(border.toString())
    }
    printRow(headers, widths)
    for (row in rows) {
        if (sectionBorders && !row[0].isEmpty()) {
            println(border.toString())
        }
        printRow(row, widths)
    }
    if (sectionBorders) {
        println(border.toString())
    }
    if (rows.isEmpty()) {
        println("暂无数据。")
    }
}
