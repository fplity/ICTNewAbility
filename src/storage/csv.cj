package ict_new_ability.storage

import std.collection.*
import ict_new_ability.model.BusinessException

func csvFields(line: String): ArrayList<String> {
    let chars = line.toRuneArray()
    let fields = ArrayList<String>()
    var i: Int64 = 0
    while (true) {
        let field = ArrayList<Rune>()
        if (i < chars.size && chars[i] == r'"') {
            i++
            var closed = false
            while (i < chars.size) {
                let char = chars[i]
                i++
                if (char == r'"') {
                    if (i == chars.size || chars[i] != r'"') {
                        closed = true
                        break
                    }
                    i++
                }
                field.add(char)
            }
            if (!closed || (i < chars.size && chars[i] != r',')) {
                throw BusinessException("CSV 引号未闭合或闭合后存在多余字符。")
            }
        } else {
            while (i < chars.size && chars[i] != r',') {
                if (chars[i] == r'"') {
                    throw BusinessException("CSV 字段中的双引号需要转义。")
                }
                field.add(chars[i])
                i++
            }
        }
        fields.add(String(field.toArray()).trimAscii())
        if (i == chars.size) {
            break
        }
        i++
    }
    return fields
}

func csvLine(fields: Array<String>): String {
    let line = StringBuilder()
    for (i in 0..fields.size) {
        if (i > 0) {
            line.append(",")
        }
        let field = fields[i]
        if (field.contains(",") || field.contains("\"")) {
            line.append("\"")
            line.append(field.replace("\"", "\"\""))
            line.append("\"")
        } else {
            line.append(field)
        }
    }
    line.append("\n")
    return line.toString()
}
