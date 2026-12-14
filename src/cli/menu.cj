package ict_new_ability.cli

import std.collection.ArrayList
import std.io.IOException
import ict_new_ability.model.*
import ict_new_ability.service.Campus
import ict_new_ability.storage.CsvStore
import ict_new_ability.storage.DataFileException

public class ConsoleMenu {
    private let store: CsvStore
    private var campus: Campus

    public init(store: CsvStore, campus: Campus) {
        this.store = store
        this.campus = campus
    }

    public func run(): Unit {
        println("\n===== 智慧校园设备运维管理分析系统 =====")
        while (true) {
            printMainMenu()
            try {
                match (readText("请输入功能编号：")) {
                    case "0" => break
                    case "1" => runAction("录入设备", addDevice)
                    case "2" => runAction("删除设备", deleteDevice)
                    case "3" => runAction("修改设备", editDevice)
                    case "4" => runAction("查询设备", queryDevices)
                    case "5" => runAction("登记工单", addOrder)
                    case "6" => runAction("变更工单状态", editOrderStatus)
                    case "7" => runAction("查询工单", queryOrders)
                    case "8" => runAction("修改工单详情", editOrderDetails)
                    case "9" => runAction("删除工单", deleteOrder)
                    case "10" => runAction("导出 CSV", exportCsv)
                    case "11" => runAction("重新导入 CSV", importCsv)
                    case "12" => runAction("写入告警日志", alert)
                    case "13" => runAction("查看统计报表", { => printReport(campus) })
                    case _ => println("【提示】菜单编号无效，请选择 0 到 13。")
                }
            } catch (_: InputEnded) {
                break
            } catch (error: InputReadException) {
                println("【失败】无法读取菜单输入。${error.message}")
                break
            } catch (_: IOException) {
                println("【失败】终端读写失败，请检查终端后重新运行。")
                break
            }
        }
        println("【提示】已退出系统。")
    }

    private func runAction(action: String, task: () -> Unit): Unit {
        try {
            task()
        } catch (error: BusinessException) {
            println("【失败】未能${action}。${error.message}")
        } catch (error: DataFileException) {
            println("【失败】未能${action}。${error.message}")
        } catch (error: InputReadException) {
            println("【失败】未能${action}。${error.message}")
        } catch (_: IOException) {
            println("【失败】未能${action}。终端读写失败，请检查终端后重试。")
        } catch (error: InputEnded) {
            println("【提示】输入已结束，已取消${action}。")
            throw error
        }
    }

    private func exportCsv(): Unit {
        persist(campus)
        println("【成功】已导出 data/device.csv 和 data/workorder.csv。")
    }

    private func importCsv(): Unit {
        let result = store.load()
        campus = result.campus
        printImport(result)
    }

    private func persist(updated: Campus): Unit {
        let backup = store.save(updated)
        campus = updated
        if (let Some(path) <- backup) {
            println("【提示】导入时曾跳过无效记录，原始 CSV 已备份到 ${path}。")
        }
    }

    private func addDevice(): Unit {
        var id = readDeviceId()
        while (campus.hasDevice(id)) {
            println("【提示】设备 ID ${id} 已存在，请重新输入。")
            id = readDeviceId()
        }
        let name = readRequired("设备名称：")
        let kind = readChoice("设备类型", deviceTypes).getOrThrow()
        let building = readChoice("安装楼栋", buildings).getOrThrow()
        let status = readChoice("设备状态", deviceStatuses).getOrThrow()
        let installedOn = readDate()
        let updated = campus.snapshot()
        updated.addDevice(Device(id, name, kind, building, status, installedOn))
        persist(updated)
        println("【成功】设备 ${id} 已录入并保存。")
    }

    private func deleteDevice(): Unit {
        let id = readDeviceId()
        let device = campus.requireDevice(id)
        let updated = campus.snapshot()
        let removed = updated.deleteDevice(id)
        persist(updated)
        println("【成功】已删除设备 ${id}，同时移除 ${removed} 张已结束工单。")
        try {
            store.logDeletion(id, device.name, removed)
        } catch (error: DataFileException) {
            println("【失败】设备 ${id} 的删除日志写入失败。${error.message}")
        }
    }

    private func editDevice(): Unit {
        let id = readDeviceId()
        let device = campus.requireDevice(id)
        println("当前楼栋 ${device.building.toString()}，状态 ${device.status.toString()}。回车保留原值。")
        let status = readChoice("新状态", deviceStatuses, allowBlank: true) ?? device.status
        let building = readChoice("新楼栋", buildings, allowBlank: true) ?? device.building
        if (status.toString() == device.status.toString() && building.toString() == device.building.toString()) {
            println("【提示】设备 ${id} 的状态和楼栋未变化，无需保存。")
            return
        }
        let updated = campus.snapshot()
        updated.changeDevice(id, status, building)
        persist(updated)
        println("【成功】设备 ${id} 已更新并保存。")
    }

    private func queryDevices(): Unit {
        let kind = readChoice("按类型筛选", deviceTypes, allowBlank: true)
        let status = readChoice("按状态筛选", deviceStatuses, allowBlank: true)
        let building = readChoice("按楼栋筛选", buildings, allowBlank: true)
        let result = campus.listDevices(filter: { device =>
            matchesChoice(kind, device.kind) && matchesChoice(status, device.status) &&
                matchesChoice(building, device.building)
        })
        if (result.isEmpty()) {
            println("【提示】没有符合筛选条件的设备。")
            return
        }
        printDevices(result)
        println("【成功】查到 ${result.size} 台设备。")
    }

    private func addOrder(): Unit {
        if (!campus.hasDevices()) {
            throw BusinessException("暂无可关联的设备，请先录入设备。")
        }
        var id = readRequired("工单 ID：")
        while (campus.hasOrder(id)) {
            println("【提示】工单 ID ${id} 已存在，请重新输入。")
            id = readRequired("工单 ID：")
        }
        var deviceId = readDeviceId()
        while (!campus.hasDevice(deviceId)) {
            println("【提示】关联设备 ${deviceId} 不存在，请重新输入。")
            deviceId = readDeviceId()
        }
        let description = readRequired("故障描述：")
        let reporter = readRequired("上报人：")
        let updated = campus.snapshot()
        updated.addOrder(WorkOrder(id, deviceId, description, reporter, Pending))
        persist(updated)
        println("【成功】工单 ${id} 已登记并保存，状态为待处理。")
    }

    private func editOrderStatus(): Unit {
        let id = readRequired("工单 ID：")
        let order = campus.requireOrder(id)
        println("当前状态 ${order.status.toString()}。")
        let status = readChoice("新工单状态", orderStatuses).getOrThrow()
        if (status.toString() == order.status.toString()) {
            println("【提示】工单 ${id} 的状态未变化，无需保存。")
            return
        }
        let updated = campus.snapshot()
        updated.changeOrderStatus(id, status)
        persist(updated)
        println("【成功】工单 ${id} 的状态已更新为${status.toString()}。")
        if (status.isCompleted() && !order.status.isCompleted()) {
            println("关联设备 ${order.deviceId} 已恢复为正常。")
        }
    }

    private func queryOrders(): Unit {
        let id = readText("按工单 ID 查询（回车显示全部）：")
        let result = if (id.isEmpty()) {
            campus.listOrders()
        } else {
            ArrayList<WorkOrder>([campus.requireOrder(id)])
        }
        if (result.isEmpty()) {
            println("【提示】暂无工单，可在菜单中登记。")
            return
        }
        printOrders(result)
        println("【成功】查到 ${result.size} 张工单。")
    }

    private func editOrderDetails(): Unit {
        let id = readRequired("工单 ID：")
        let order = campus.requireOrder(id)
        let description = readText("新故障描述（回车保留）：")
        let reporter = readText("新上报人（回车保留）：")
        let nextDescription = if (description.isEmpty()) { order.description } else { description }
        let nextReporter = if (reporter.isEmpty()) { order.reporter } else { reporter }
        if (nextDescription == order.description && nextReporter == order.reporter) {
            println("【提示】工单 ${id} 的详情未变化，无需保存。")
            return
        }
        let updated = campus.snapshot()
        updated.changeOrderDetails(id, nextDescription, nextReporter)
        persist(updated)
        println("【成功】工单 ${id} 的详情已更新并保存。")
    }

    private func deleteOrder(): Unit {
        let id = readRequired("工单 ID：")
        let updated = campus.snapshot()
        updated.deleteOrder(id)
        persist(updated)
        println("【成功】工单 ${id} 已删除。")
    }

    private func alert(): Unit {
        let result = campus.listDevices(filter: { device => device.status.isAbnormal() })
        if (result.isEmpty()) {
            println("【提示】未发现异常设备，无需写入告警日志。")
            return
        }
        printDevices(result)
        store.logAlerts(result)
        println("【成功】已追加 ${result.size} 条告警到 data/alert.log。")
    }
}
