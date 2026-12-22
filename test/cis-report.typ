// Renders the result of the CIS benchmark as PDF, see ../report.sh.
// The input is written by sut-ctx/home/metal/inputs/cis-benchmark.sh, which also describes the format.

#let title = sys.inputs.title
#let created = sys.inputs.created
// further properties of the tested image, one "<key>: <value>" per line
#let properties = sys.inputs.at("properties", default: "")
#let lines = read(sys.inputs.audit).split("\n")

// returns the remainder of all lines starting with the given keyword
#let entries(keyword) = {
  lines.filter(l => l.starts-with(keyword + " ")).map(l => l.slice(keyword.len() + 1).trim())
}

#let key-value(line) = {
  let (key, ..value) = line.split(": ")
  (key, value.join(": "))
}

// splits "5.2.15_ssh_cry_kex some text"
#let check(line) = {
  let (full-name, ..text) = line.split(" ")
  let (id, ..name) = full-name.split("_")
  (id: id, name: name.join(" "), text: text.join(" ", default: "").trim())
}

// messages of the failed parts of a check, e.g. "OK{sshd is installed} KO{foo is not set}"
#let findings(text) = {
  let messages = text
    .matches(regex("(OK|KO|WARN)\{(.*?)\}(?:\s|$)"))
    .filter(m => m.captures.at(0) == "KO")
    .map(m => m.captures.at(1).replace("\\n", " "))
    .join("; ", default: "")
  // long messages, e.g. a list of all available updates, are not helpful in the report
  if messages.clusters().len() > 600 { messages.clusters().slice(0, 600).join() + " [...]" } else { messages }
}

#let by-id(checks) = checks.sorted(key: c => c.id.split(".").map(int))

#let results = by-id(
  entries("OK").map(l => (passed: true, ..check(l))) + entries("KO").map(l => (passed: false, ..check(l)))
)
#let passed = results.filter(c => c.passed)
#let disabled = by-id(entries("DISABLED").map(check))
#let not-testable = by-id(entries("NOTTESTABLE").map(check))
#let adjusted = by-id(entries("ADJUSTED").map(check))
#let nonblocking-reasons = entries("NONBLOCKING").map(check).map(c => (c.id, c.text)).to-dict()

#let failed = results.filter(c => not c.passed)
#let blocking = failed.filter(c => c.id not in nonblocking-reasons)
#let nonblocking = failed.filter(c => c.id in nonblocking-reasons)

// a report must not be created from an incomplete result
#let summary = entries("AUDIT_SUMMARY").join("\n", default: "")
#let count(name) = {
  let m = summary.match(regex(name + ":(\d+)"))
  assert(m != none, message: "audit result is incomplete: " + name + " is missing")
  int(m.captures.first())
}
#let available = count("TOTAL_CHECKS_AVAIL")
#assert(results.len() > 0, message: "audit result does not contain any executed check")
#assert.eq(results.len(), count("RUN_CHECKS"), message: "number of executed checks does not match the summary")
#assert.eq(passed.len(), count("PASSED_CHECKS"), message: "number of passed checks does not match the summary")
#assert.eq(
  disabled.len() + not-testable.len(),
  available - results.len(),
  message: "number of disabled and not testable checks does not match the summary",
)

#let green = rgb("#18794e")
#let red = rgb("#b42318")
#let status = if blocking.len() == 0 { ("PASSED", green) } else { ("FAILED", red) }

#set document(title: "CIS benchmark report " + title, author: "metal-stack")
#set text(font: "Libertinus Serif", size: 9.5pt, lang: "en")
#set page(
  paper: "a4",
  margin: (x: 1.8cm, top: 1.8cm, bottom: 2cm),
  footer: context {
    set text(size: 8pt, fill: luma(90))
    [#title, created #created #h(1fr) #counter(page).display("1 / 1", both: true)]
  },
)
#show heading.where(level: 1): set text(size: 19pt)
#show heading.where(level: 2): set text(size: 12.5pt)
#show heading.where(level: 2): set block(above: 1.6em, below: 0.8em)

#let mono(s) = text(font: "DejaVu Sans Mono", size: 7.5pt, s)

#let property-table(rows) = table(
  columns: (3.6cm, 1fr),
  stroke: (bottom: 0.4pt + luma(210)),
  inset: (x: 4pt, y: 4pt),
  ..rows.map(((key, value)) => (text(fill: luma(70), key), value)).flatten(),
)

#let check-table(last, checks, content) = table(
  columns: (1.9cm, 5.6cm, 1fr),
  stroke: (bottom: 0.4pt + luma(210)),
  inset: (x: 4pt, y: 4pt),
  fill: (_, y) => if y == 0 { luma(235) },
  table.header[*Check*][*Name*][*#last*],
  ..checks.map(c => (c.id, c.name, content(c))).flatten(),
)

= CIS benchmark report
#text(size: 12pt)[metal-stack image #title]

#block(above: 1.4em, grid(
  columns: (auto, 1fr),
  column-gutter: 12pt,
  align: horizon,
  box(fill: status.at(1), inset: (x: 14pt, y: 9pt), radius: 2pt, text(fill: white, size: 13pt, weight: "bold", status.at(0))),
  text(size: 11pt)[#passed.len() of #results.len() executed checks passed (#calc.round(100 * passed.len() / results.len(), digits: 2) %)],
))

#property-table((
  ("failed", [#blocking.len() blocking, #nonblocking.len() non-blocking]),
  ("not testable", [#not-testable.len() of #available available checks, no result]),
  ("disabled", [#disabled.len() of #available available checks]),
  ("adjusted", [#adjusted.len() of the executed checks]),
))

== Tested image
#property-table((
  ..properties.split("\n").filter(l => l != "").map(key-value).map(((k, v)) => (k, mono(v))),
  ..entries("INFO").map(key-value).map(((k, v)) => (k, mono(v))),
))

== Scope
- The image was installed to a disk and booted as a virtual machine, the benchmark ran inside of this machine. The report covers the image, not the configuration of a deployed machine.
- The virtual machine was booted with a test kernel. Checks for kernel modules refer to the kernel of the image, checks for kernel parameters to the test kernel.
- Not testable means that a check has neither passed nor failed: the result depends on something that does not exist in the test environment. These checks have to be verified on a deployed machine.
- Disabled checks were not executed on purpose, because of a known deviation or because they do not apply. If the reason refers to a measure outside of the image, this report does not verify that measure.
- Most checks compare configuration files with an expected value. They do not test whether a measure is effective.
- The benchmark does not officially support Debian 13 yet. The numbering refers to the CIS benchmark of an earlier Debian version.

#if blocking.len() > 0 [
  == Failed checks (#blocking.len())
  #check-table("Finding", blocking, c => findings(c.text))
]

#if nonblocking.len() > 0 [
  == Failed checks which do not block the release (#nonblocking.len())
  #check-table("Reason and finding", nonblocking, c => [#nonblocking-reasons.at(c.id). \ Finding: #findings(c.text)])
]

#if not-testable.len() > 0 [
  == Checks which are not testable in this environment (#not-testable.len())
  #check-table("Reason", not-testable, c => c.text)
]

#if adjusted.len() > 0 [
  == Checks with an adjusted expectation (#adjusted.len())
  #check-table("Reason", adjusted, c => c.text)
]

#if disabled.len() > 0 [
  == Disabled checks (#disabled.len())
  #check-table("Reason", disabled, c => c.text)
]

== Executed checks (#results.len())
#check-table("Result", results, c => if c.passed { "passed" } else { text(fill: red, weight: "bold", "FAILED") })
