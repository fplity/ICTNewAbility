package ict_new_ability

import std.io.IOException
import ict_new_ability.cli.*
import ict_new_ability.storage.CsvStore
import ict_new_ability.storage.DataFileException

main(args: Array<String>): Int64 {
    let reportOnly = args.size == 1 && args[0] == "--report"
    if (args.size > 0 && !reportOnly) {
        println("【提示】用法：cjpm run  或  cjpm run --run-args=\"--report\"")
        return 2
    }
    let store = CsvStore("data")
    try {
        store.withSession({ =>
            let result = store.load()
            printImport(result)
            if (reportOnly) {
                printReport(result.campus)
            } else {
                ConsoleMenu(store, result.campus).run()
            }
        })
    } catch (error: DataFileException) {
        println("【失败】无法完成数据文件操作。${error.message}")
        return 1
    } catch (_: IOException) {
        println("【失败】输入或输出遇到错误，请检查终端后重新运行。")
        return 1
    }
    return 0
}
