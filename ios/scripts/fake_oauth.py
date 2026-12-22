#!/usr/bin/env python3
"""Servizio di accesso finto (OAuth) per le prove: pagina con «Consenti» e scambio del codice."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse


class H(BaseHTTPRequestHandler):
    def answer(self, body, kind):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.end_headers()
        self.wfile.write(body.encode())

    def do_GET(self):
        q = parse_qs(urlparse(self.path).query)
        back = f"{q.get('redirect_uri', [''])[0]}?code=CODICE&state={q.get('state', [''])[0]}".replace("&", "&amp;")
        self.answer(f'<html lang="it"><meta name="viewport" content="width=device-width"><body style="font:20px -apple-system;padding:40px"><h2>Servizio di prova</h2><p>MyPhotoLibrary vuole leggere i tuoi file.</p><p><a href="{back}">Consenti</a></p>', "text/html; charset=utf-8")

    def do_POST(self):
        self.answer(json.dumps({"access_token": "finto", "token_type": "Bearer", "refresh_token": "finto", "expires_in": 3600}), "application/json")


HTTPServer(("127.0.0.1", 18081), H).serve_forever()
