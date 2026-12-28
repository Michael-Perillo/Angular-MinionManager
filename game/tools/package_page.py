#!/usr/bin/env python3
"""Export the browser build and package it for a private claude.ai page.

    python3 game/tools/package_page.py

Pages there may hold at most 32 MiB per file and Godot's engine file is larger, so it is
split in two and joined again while it downloads. They also only serve known file types to
visitors, which leaves out Godot's .pck, so the game data travels as base64 text. The plain export in build/web works on
any ordinary web host.
"""
import base64
import pathlib
import shutil
import subprocess

GAME = pathlib.Path(__file__).resolve().parent.parent
WEB = GAME / "build" / "web"
PAGE = GAME / "build" / "page"
PART = 24 * 1024 * 1024

JOIN = """<meta name="claude:search" content="Schemes as a Service, a playable greybox prototype of a \
strategy game about running an evil company's workflow. Commit tickets to a sprint, press start and watch \
the board run. Plain boxes, four quarters, about ten minutes a run.">
<script>
{
	const parts = PARTS;
	const plain = window.fetch.bind(window);
	window.fetch = async (what, options) => {
		if (String(what.url || what).endsWith('index.pck')) {
			const reply = await plain('index.pck.txt');
			if (!reply.ok) return reply;
			const text = atob(await reply.text());
			return new Response(Uint8Array.from(text, (c) => c.charCodeAt(0)));
		}
		if (!String(what.url || what).endsWith('index.wasm')) return plain(what, options);
		const body = new ReadableStream({
			async start(out) {
				try {
					for (const part of parts) {
						const reply = await plain(part);
						if (!reply.ok) throw new Error('Could not load ' + part);
						const reader = reply.body.getReader();
						for (let r = await reader.read(); !r.done; r = await reader.read()) out.enqueue(r.value);
					}
					out.close();
				} catch (e) { out.error(e); }
			}
		});
		return new Response(body, { headers: { 'content-type': 'application/wasm' } });
	};
}
</script>
</head>"""


def main() -> None:
    WEB.mkdir(parents=True, exist_ok=True)
    subprocess.run(["godot", "--headless", "--path", str(GAME), "--export-release", "Web"], check=True)
    shutil.rmtree(PAGE, ignore_errors=True)
    PAGE.mkdir(parents=True)
    names = []
    for file in sorted(WEB.iterdir()):
        if file.suffix == ".wasm":
            data = file.read_bytes()
            for i in range(0, len(data), PART):
                names.append(f"engine{len(names)}.wasm")
                (PAGE / names[-1]).write_bytes(data[i:i + PART])
        elif file.suffix == ".pck":
            (PAGE / "index.pck.txt").write_text(base64.b64encode(file.read_bytes()).decode())
        elif file.name != "index.html" and file.suffix != ".import":
            shutil.copy(file, PAGE)
    html = (WEB / "index.html").read_text()
    assert html.count("</head>") == 1
    html = html.replace("</head>", JOIN.replace("PARTS", str(names)))
    html = html.replace("<title>Greybox</title>", "<title>Schemes as a Service: greybox</title>")
    (PAGE / "index.html").write_text(html)
    print("Wrote", PAGE)


if __name__ == "__main__":
    main()
