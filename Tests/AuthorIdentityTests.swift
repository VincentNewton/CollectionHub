// Run: swiftc CollectionHubApp/Models/Entities.swift Tests/AuthorIdentityTests.swift -o /tmp/author-identity-tests && /tmp/author-identity-tests
import Foundation

@main
struct AuthorIdentityTests {
    static func main() {
        precondition(AuthorCountry.allCases.count >= 100)
        precondition(AuthorCountry.allCases.contains(.colombia))
        precondition(AuthorEra.options(for: "中国").contains(.tang))
        precondition(AuthorEra.options(for: "意大利").contains(.classical))
        precondition(AuthorEra.options(for: "意大利").contains(.renaissance))
        precondition(AuthorEra.options(for: "日本") == [.ancient, .modernContemporary])
        precondition(AuthorEra.options(for: "哥伦比亚").isEmpty)
        var cases: [(String, String, String, String)] = [
            ("【英】奥威尔", "奥威尔", "英国", ""),
            ("【宋】王安石", "王安石", "中国", "宋"),
            ("[英国] 乔治·奥威尔", "乔治·奥威尔", "英国", ""),
            ("（唐朝）李白", "李白", "中国", "唐"),
            ("【中国】【北宋】王安石", "王安石", "中国", "北宋"),
            ("[中国·宋] 王安石", "王安石", "中国", "宋"),
            ("（中国／唐代）李白", "李白", "中国", "唐"),
            ("[中国]·(宋)·王安石", "王安石", "中国", "宋"),
            ("中国·北宋·王安石", "王安石", "中国", "北宋"),
            ("英国 · 乔治·奥威尔", "乔治·奥威尔", "英国", ""),
            ("英·乔治·奥威尔", "乔治·奥威尔", "英国", ""),
            ("法：阿尔贝·加缪", "阿尔贝·加缪", "法国", ""),
            ("【英國】喬治·奧威爾", "喬治·奧威爾", "英国", ""),
            ("【中國·唐朝】李白", "李白", "中国", "唐"),
            ("[（宋）] 王安石", "王安石", "中国", "宋"),
            ("【英·现代】奥威尔", "奥威尔", "英国", "现代"),
            ("[英]（现代）奥威尔", "奥威尔", "英国", "现代"),
            ("鲁迅", "鲁迅", "", ""),
            ("乔治·奥威尔", "乔治·奥威尔", "", ""),
            ("英国文学", "英国文学", "", ""),
            ("【未知】某人", "【未知】某人", "", ""),
            ("【英·未知】某人", "【英·未知】某人", "", ""),
            ("【英·宋】某人", "【英·宋】某人", "", ""),
            ("【英】", "【英】", "", ""),
            ("", "", "", "")
        ]
        for (open, close) in [("[", "]"), ("【", "】"), ("（", "）"), ("(", ")"), ("［", "］"), ("〔", "〕"), ("〖", "〗")] {
            cases.append(("\(open)英\(close)乔治·奥威尔", "乔治·奥威尔", "英国", ""))
            for separator in ["·", "•", "・", "/", "／", "-", "，", "、", " "] {
                cases.append(("\(open)中国\(separator)北宋\(close) 王安石", "王安石", "中国", "北宋"))
            }
        }
        for (input, name, country, era) in cases {
            let parsed = AuthorIdentity.parse(input)
            precondition(parsed.name == name && parsed.country == country && parsed.era == era, "Failed: \(input) -> \(parsed)")
        }
        let countries = [
            ("英", "英国"), ("英国", "英国"), ("英國", "英国"), ("【英】", "英国"),
            (" 美 ", "美国"), ("美國", "美国"), ("法", "法国"), ("法國", "法国"),
            ("德", "德国"), ("日", "日本"), ("俄", "俄罗斯"), ("中", "中国"),
            ("中國", "中国"), ("瑞士", "瑞士"), ("", ""), ("待核实", "待核实")
        ]
        for (input, expected) in countries {
            precondition(AuthorIdentity.normalizeCountry(input) == expected, input)
        }
        print("Passed \(cases.count) author prefix and \(countries.count) country normalization cases")
    }
}
