# #5019 — corre id_de_soporte() TAL CUAL está en FactuPOS Print, sin abrir la app: python leer_id.py factupos_print_client.py
import ast, os, sys
t = open(sys.argv[1], encoding='utf-8').read()
f = next(n for n in ast.parse(t).body if isinstance(n, ast.FunctionDef) and n.name == 'id_de_soporte')
g = {'os': os, 'IS_LINUX': False}
exec(ast.get_source_segment(t, f), g)
print(g['id_de_soporte']())
