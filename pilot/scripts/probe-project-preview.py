"""Run in a spare terminal. Pass the printed port to --probe-preview-port
alongside --probe-project-continuity. Stop the server with Control-C.
"""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import sys
import time
from threading import Event

first_load = Event()


class FieldNotes(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/" and "--delayed" in sys.argv and not first_load.is_set():
            first_load.set()
            time.sleep(3.5)
        page = "Notebook" if self.path.startswith("/details.html") else "Observations"
        body = ("""<!doctype html><html lang="en"><meta charset="utf-8"><title>Field Notes</title>
<script>window.initialViewport = [innerWidth, innerHeight];</script>
<style>
[hidden]{display:none}
body{font:14px system-ui;margin:0;background:#fafafa;color:#202020}
nav,main{margin:0 auto;max-width:680px;padding:18px 7%}
nav{display:flex;justify-content:space-between;border-bottom:1px solid #d6d6d6}a{color:inherit}
h1{font:38px Georgia;margin:12px 0}p{color:#555}
li{padding:15px 0;list-style:none;border-top:1px solid #ddd;display:flex;justify-content:space-between}
ul{padding:0}
button{border:1px solid #aaa;border-radius:6px;padding:6px 14px;background:white}
button.active{color:white;background:#222}
</style>
<nav><b>Field Notes</b><a href="/details.html">Notebook</a></nav><main><h1>""" + page + """</h1>
<p>San Francisco / Coastal survey</p>
<button class="active" onclick="filterSites(this,false)">All sites</button>
<button onclick="filterSites(this,true)">Sutro Baths</button>
<ul><li><strong>North pool</strong>12 Dec</li><li><strong>Cliffside trail</strong>10 Dec</li><li id="all"><strong>Ocean Beach</strong>8 Dec</li></ul></main>
<script>
function filterSites(button, limited) {
    document.querySelector(".active").classList.remove("active");
    button.classList.add("active");
    document.getElementById("all").hidden = limited;
}
</script></html>""").encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


with ThreadingHTTPServer(("127.0.0.1", 0), FieldNotes) as local:
    print(local.server_port, flush=True)
    try:
        local.serve_forever()
    except KeyboardInterrupt:
        pass
