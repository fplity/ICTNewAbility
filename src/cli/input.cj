package ict_new_ability.cli

import std.convert.*
import std.env.getStdIn
import std.io.IOException
import ict_new_ability.model.*

class InputEnded <: Exception {}

class InputReadException <: Exception {
    init(message: String) {
        super(message)
    }
}

func readText(prompt: String): String {
    print(prompt)
    let input = try {
        getStdIn().readln()
    } catch (_: IllegalArgumentException) {
        throw InputReadException("终端输入包含无法识别的字符，请使用 UTF-8 编码后重试。")
    } catch (_: IOException) {
        throw InputReadException("无法读取终端输入，请检查终端后重试。")
    }
    if (let Some(line) <- input) {
        return line.trimAscii()
    }
    throw InputEnded()
}

func readRequired(prompt: String): String {
    var text = readText(prompt)
    while (text.isEmpty()) {
        println("【提示】输入不能为空，请重新输入。")
        text = readText(prompt)
    }
    return text
}

func readDeviceId(): Int64 {
    let prompt = "设备 ID（${deviceIdMin}～${deviceIdMax}）："
    var id = parseDeviceId(readText(prompt))
    while (id.isNone()) {
        println("【提示】设备 ID 无效，请输入范围内的整数。")
        id = parseDeviceId(readText(prompt))
    }
    return id.getOrThrow()
}

func readDate(): String {
    let prompt = "安装日期（YYYY-MM-DD）："
    var date = readText(prompt)
    while (!validDate(date)) {
        println("【提示】安装日期无效，请重新输入有效日期。")
        date = readText(prompt)
    }
    return date
}

func readChoice<T>(label: String, choices: Array<T>, allowBlank!: Bool = false): Option<T> where T <: ToString {
    let legend = StringBuilder()
    for (i in 0..choices.size) {
        if (i > 0) {
            legend.append("  ")
        }
        legend.append("${i + 1}.${choices[i].toString()}")
    }
    let blankHint = if (allowBlank) { "，可直接回车" } else { "" }
    let prompt = "${label}（${legend.toString()}${blankHint}）："
    var input = readText(prompt)
    while (!allowBlank || !input.isEmpty()) {
        if (let Some(index) <- Int64.tryParse(input)) {
            if (index >= 1 && index <= choices.size) {
                return Some(choices[index - 1])
            }
        }
        if (let Some(choice) <- findChoice(input, choices)) {
            return Some(choice)
        }
        println("【提示】选项无效，请重新输入。")
        input = readText(prompt)
    }
    return None
}

func matchesChoice<T>(filter: Option<T>, value: T): Bool where T <: ToString {
    if (let Some(choice) <- filter) {
        return choice.toString() == value.toString()
    }
    return true
}
