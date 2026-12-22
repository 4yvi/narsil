import ConsoleCore

/// Made-up terminal output for the demo mode, with ANSI colours.
enum DemoOutput {
    private static let esc = "\u{1b}["
    private static func paint(_ code: String, _ text: String) -> String { "\(esc)\(code)m\(text)\(esc)0m" }
    private static func green(_ text: String) -> String { paint("32", text) }
    private static func red(_ text: String) -> String { paint("31", text) }
    private static func blue(_ text: String) -> String { paint("34", text) }
    private static func dim(_ text: String) -> String { paint("90", text) }
    private static func bold(_ text: String) -> String { paint("1", text) }
    private static func orange(_ text: String) -> String { paint("38;2;217;120;87", text) }
    private static func link(_ url: String, _ text: String) -> String {
        "\u{1b}]8;;\(url)\u{1b}\\\(blue(text))\u{1b}]8;;\u{1b}\\"
    }

    static var claude: String {
        """
        \(orange("✻")) \(bold("Claude Code")) \(dim("demo"))
          \(dim("~/Projects/shop-api"))

        \(dim("❯")) the checkout test fails one run out of five, find out why

        \(green("●")) \(bold("Read"))(tests/checkout.test.ts)
          \(dim("└ 84 lines"))

        \(green("●")) The test reads the order before the payment webhook has arrived.
          It passes only when the webhook is quick. See \(blue("src/payments/webhook.ts:42")).

        \(green("●")) \(bold("Update"))(tests/checkout.test.ts)
          \(red("- await sleep(200)"))
          \(green("+ await waitFor(() => order.status === 'paid')"))

        \(green("●")) \(bold("Bash"))(npm test -- checkout --repeat 20)
          \(dim("└ Running…"))

        \(orange("✳ Verifying…")) \(dim("(32s · esc to interrupt)"))

        \(dim("❯")) \u{20}
        """
    }

    static var codex: String {
        """
        \(bold(">_ OpenAI Codex")) \(dim("demo"))

        \(dim("›")) add a rate limit to POST /orders

        \(dim("•")) Explored src/routes/orders.ts
        \(dim("•")) Edited src/routes/orders.ts \(green("+18")) \(red("-2"))
        \(dim("•")) Ran npm test
          \(dim("└")) \(green("48 passed"))

        The endpoint now allows 30 requests a minute for each key and answers 429 after that.
        Details: \(link("https://example.com/docs/rate-limits", "rate limit notes"))

        \(dim("›")) \u{20}
        """
    }

    static var opencode: String {
        """
        \(bold("opencode")) \(dim("demo"))

        \(dim("┃")) redo the hero section of the landing page

        \(dim("■")) Read  src/components/Hero.astro
        \(dim("■")) Edit  src/components/Hero.astro  \(green("+36")) \(red("-21"))

        \(paint("33", "△ Permission required"))
          Run \(bold("rm -rf public/old-hero")) to remove the old images?

          \(paint("7", " Allow once "))  Allow always  Reject\u{1b}[?25l
        """
    }

    static var shell: String {
        """
        \(blue("~/Projects/shop-api")) \(green("(main)")) » git log --oneline -3
        \(paint("33", "a1b2c3d")) Rate limit for POST /orders
        \(paint("33", "d4e5f6a")) Fix the webhook retry
        \(paint("33", "0b1c2d3")) Add order export
        \(blue("~/Projects/shop-api")) \(green("(main)")) » \u{20}
        """
    }

    /// An invented conversation for the preview of a past session.
    static func past(_ title: String) -> [TranscriptEntry] {
        [
            .prompt(title),
            .answer("I'll look at how the payment endpoint handles a repeated request."),
            .action(name: "Read", detail: "src/routes/payments.ts", result: "export async function createPayment(req) {"),
            .answer("Nothing stops a retry from charging twice. I'll store an `Idempotency-Key` and return the first answer."),
            .action(name: "Edit", detail: "src/routes/payments.ts", result: "Added 24 lines, removed 3"),
            .action(name: "Bash", detail: "npm test payments", result: "PASS  test/payments.test.ts\n  ✓ charges once\n"
                    + "  ✓ repeats the first answer\n  ✓ rejects a reused key with another body\nTests: 3 passed"),
            .prompt("how long do we keep the keys?"),
            .answer("""
                **24 hours**, then they expire. To change it:

                ```
                IDEMPOTENCY_TTL=86400
                ```
                """)
        ]
    }
}
