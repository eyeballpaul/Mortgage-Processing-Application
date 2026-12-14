#!/usr/bin/env python3
"""Generate fictional PDF samples for prototype classifier experiments."""

import argparse
from pathlib import Path


def pdf_text(value):
    return value.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def make_pdf(lines, variant):
    commands = ["BT", "/F1 14 Tf", "48 780 Td"]
    for index, line in enumerate(lines):
        if index:
            commands.append(f"0 -{24 + (variant % 3) * 2} Td")
        commands.append(f"({pdf_text(line)}) Tj")
    commands.append("ET")
    stream = "\n".join(commands).encode("ascii")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
        b"<< /Length " + str(len(stream)).encode("ascii") + b" >>\nstream\n" + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    result = bytearray(b"%PDF-1.4\n")
    offsets = []
    for number, content in enumerate(objects, 1):
        offsets.append(len(result))
        result.extend(f"{number} 0 obj\n".encode("ascii") + content + b"\nendobj\n")
    xref = len(result)
    result.extend(f"xref\n0 {len(objects) + 1}\n".encode("ascii"))
    result.extend(b"0000000000 65535 f \n")
    for offset in offsets:
        result.extend(f"{offset:010d} 00000 n \n".encode("ascii"))
    result.extend(
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode("ascii")
    )
    return bytes(result)


def sample_lines(kind, index):
    header = ["FICTIONAL DEMONSTRATION ONLY", f"Sample reference DEMO-{index:02}"]
    if kind == "proof-of-address":
        return header + [
            "Example household statement",
            f"Resident: Demo Person {index}",
            f"Address: {index + 10} Example Lane, Sampleton, ZZ1 1ZZ",
            f"Statement date: 2025-{index:02}-15",
            "Service: Example household account",
        ]
    if kind == "proof-of-income":
        return header + [
            "Example earnings statement",
            f"Employee: Demo Person {index}",
            f"Gross pay: GBP {2100 + index * 137}.00",
            "Pay period: Monthly",
            f"Payment date: 2025-{index:02}-25",
            "Employer: Example Company",
        ]
    if kind == "proof-of-identity":
        return header + [
            "Example identity record - not an identity document",
            f"Name: Demo Person {index}",
            "Document kind: Fictional identity record",
            f"Expiry date: 2030-{index:02}-28",
            f"Reference: EXAMPLE-{1000 + index}",
        ]
    raise ValueError(f"Unknown sample class: {kind}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New directory for generated files; must not already exist")
    output = parser.parse_args().output
    output.mkdir()
    for split, indices in (("training", range(1, 6)), ("evaluation", range(6, 8))):
        for kind in ("proof-of-address", "proof-of-income", "proof-of-identity"):
            directory = output / split / kind
            directory.mkdir(parents=True)
            for index in indices:
                (directory / f"sample-{index:02}.pdf").write_bytes(make_pdf(sample_lines(kind, index), index))
    print(f"Generated 15 training and 6 evaluation PDFs in {output}. All content is fictional.")


if __name__ == "__main__":
    main()
