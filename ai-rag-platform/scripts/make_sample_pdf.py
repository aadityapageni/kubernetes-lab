"""Write a small text-only PDF using only the standard library.

Usage: python3 scripts/make_sample_pdf.py sample.pdf
Used by the unit tests and to create a sample file for the ingestion walkthrough.
"""

import sys

SAMPLE_PAGES = [
    [
        "Project Aurora - Operations Handbook",
        "Aurora is the internal codename for the storage migration.",
        "The migration window is every second Saturday at 02:00 UTC.",
    ],
    [
        "Escalation policy",
        "Page the on-call engineer first, then the platform lead.",
        "The Aurora rollback must be completed within 45 minutes.",
    ],
]


def _escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def make_pdf(pages: list[list[str]] | None = None) -> bytes:
    pages = pages or SAMPLE_PAGES
    objects: list[bytes] = []

    def add(body: str) -> int:
        objects.append(body.encode("latin-1"))
        return len(objects)

    add("<< /Type /Catalog /Pages 2 0 R >>")  # 1
    add("")  # 2: Pages, filled in below
    font = add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")  # 3
    page_ids = []
    for lines in pages:
        commands = ["BT /F1 12 Tf 72 720 Td 16 TL"]
        commands += [f"({_escape(line)}) Tj T*" for line in lines]
        commands.append("ET")
        stream = "\n".join(commands)
        content = add(f"<< /Length {len(stream)} >>\nstream\n{stream}\nendstream")
        page_ids.append(
            add(
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
                f"/Contents {content} 0 R /Resources << /Font << /F1 {font} 0 R >> >> >>"
            )
        )
    kids = " ".join(f"{i} 0 R" for i in page_ids)
    objects[1] = f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode()

    out = bytearray(b"%PDF-1.4\n")
    offsets = []
    for number, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += f"{number} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
    for offset in offsets:
        out += f"{offset:010d} 00000 n \n".encode()
    out += (
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\n"
        f"startxref\n{xref}\n%%EOF\n"
    ).encode()
    return bytes(out)


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else "sample.pdf"
    with open(target, "wb") as handle:
        handle.write(make_pdf())
    print(f"wrote {target}")
