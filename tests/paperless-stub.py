"""Stand-in for the Paperless-ngx API, answering as version 3.6 does.

    paperless-stub.py <port file>

Listens on a free localhost port and writes it to the port file.
"""

import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

TOKEN = "stub-token"
FILE = b"%PDF-1.7\n\x00\xff scan\n"
NAMES = {
    "tags": {7: "agent:health"},
    "correspondents": {3: "Krankenkasse"},
    "document_types": {5: "Bescheid"},
}


def document(pk, title, filename):
    return {
        "id": pk,
        "title": title,
        "created": "2026-03-04",
        "correspondent": 3,
        "document_type": None,
        "tags": [7, 99],
        "original_file_name": filename,
        "notes": [{"note": "Frist beachten"}],
        "content": "Haushaltshilfe\nGenehmigung",
    }


DOCUMENTS = {
    1: document(1, "Bescheid\tMärz", "../Bescheid #1 (März).pdf"),
    # Its download breaks off halfway.
    2: document(2, "Rechnung", "Rechnung.pdf"),
}


class Handler(BaseHTTPRequestHandler):
    def answer(self, status, body, content_type="application/json", length=None):
        if content_type == "application/json":
            body = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(length or len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        parts = url.path.strip("/").split("/")[1:]
        if self.headers["Authorization"] != f"Token {TOKEN}":
            self.answer(401, {"detail": "Invalid token."})
        elif parts[0] in NAMES:
            results = [
                {"id": pk, "name": name, "document_count": 2}
                for pk, name in NAMES[parts[0]].items()
            ]
            self.answer(200, {"count": len(results), "results": results})
        elif len(parts) == 1:
            self.search(query)
        elif int(parts[1]) not in DOCUMENTS:
            self.answer(404, {"detail": "No Document matches the given query."})
        elif len(parts) == 2:
            self.answer(200, DOCUMENTS[int(parts[1])])
        else:
            missing = 100 if parts[1] == "2" else 0
            self.answer(200, FILE, "application/pdf", len(FILE) + missing)

    def search(self, query):
        if "query" in query and "more_like_id" in query:
            reason = "Specify only one of text, title_search, query, or more_like_id."
            self.answer(400, {"detail": reason})
        elif query.get("query") == ["created:gestern"]:
            reason = "Invalid date value 'gestern' for field 'created'."
            self.answer(400, {"query": [reason]})
        elif query.get("more_like_id") == ["404"]:
            self.answer(403, b"Invalid more_like_id", "text/html")
        elif query.get("more_like_id") == ["500"]:
            self.answer(500, b"", "text/html")
        else:
            found = [] if query.get("query") == ["nothing"] else [DOCUMENTS[1]]
            self.answer(200, {"count": len(found), "results": found})

    def log_message(self, *args):
        pass


server = HTTPServer(("127.0.0.1", 0), Handler)
port_file = Path(sys.argv[1])
port_file.with_suffix(".new").write_text(str(server.server_port))
port_file.with_suffix(".new").rename(port_file)
server.serve_forever()
