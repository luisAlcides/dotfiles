#!/usr/bin/env python3
import os
import re
import subprocess
import sys

# Códigos de color para la terminal
GREEN = "\033[92m"
YELLOW = "\033[93m"
RED = "\033[91m"
CYAN = "\033[96m"
BOLD = "\033[1m"
RESET = "\033[0m"

def print_success(message):
    print(f"{GREEN}✔ {message}{RESET}")

def print_warning(message):
    print(f"{YELLOW}⚠ {message}{RESET}")

def print_error(message):
    print(f"{RED}✘ {message}{RESET}", file=sys.stderr)

def print_info(message):
    print(f"{CYAN}ℹ {message}{RESET}")

def natural_sort_key(s):
    # Divide la cadena en segmentos numéricos y no numéricos
    # Convierte los segmentos numéricos a enteros para ordenación natural correcta.
    # Ej: "541.5" -> ('', 541, '.', 5, '')
    return tuple(int(x) if x.isdigit() else x for x in re.split(r'(\d+)', s))

def main():
    print(f"{BOLD}=== Mezclador de PDFs (Formato + Plano Intercalados) ==={RESET}\n")

    # El directorio objetivo es el especificado como argumento, o el actual por defecto
    target_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    if not os.path.isdir(target_dir):
        print_error(f"El directorio '{target_dir}' no existe.")
        sys.exit(1)

    print_info(f"Escaneando directorio: {os.path.abspath(target_dir)}")

    # Listar todos los archivos PDF en el directorio
    try:
        files = [f for f in os.listdir(target_dir) if f.lower().endswith('.pdf')]
    except Exception as e:
        print_error(f"No se pudo leer el directorio: {e}")
        sys.exit(1)
    
    # Patrones para buscar F<id>.pdf y P<id>.pdf (insensible a mayúsculas/minúsculas)
    # Permite letras, números, puntos, guiones y guiones bajos en el ID
    f_pattern = re.compile(r'^F([\d.\-_a-zA-Z]+)\.pdf$', re.IGNORECASE)
    p_pattern = re.compile(r'^P([\d.\-_a-zA-Z]+)\.pdf$', re.IGNORECASE)

    formats = {}
    plans = {}

    for f in files:
        f_match = f_pattern.match(f)
        if f_match:
            doc_id = f_match.group(1)
            formats[doc_id] = f
            continue
        
        p_match = p_pattern.match(f)
        if p_match:
            doc_id = p_match.group(1)
            plans[doc_id] = f
            continue

    if not formats and not plans:
        print_error("No se encontraron archivos PDF que sigan el patrón 'F<número>.pdf' o 'P<número>.pdf'.")
        sys.exit(1)

    # Obtener todos los IDs de formato, ordenados numéricamente
    sorted_format_ids = sorted(list(formats.keys()), key=natural_sort_key)

    pairs_to_merge = []
    missing_plans = []
    matched_plans = set()  # Para rastrear qué planos fueron asignados

    for doc_id in sorted_format_ids:
        f_file = formats[doc_id]
        
        # Buscar plano correspondiente
        # 1. Intento directo (ej: P541.5-1.pdf para F541.5-1.pdf)
        p_file = plans.get(doc_id)
        is_shared = False
        
        if not p_file:
            # 2. Intento de plano compartido eliminando sufijo (ej: P541.5.pdf para F541.5-1.pdf)
            base_id = re.split(r'[-_]', doc_id)[0]
            p_file = plans.get(base_id)
            if p_file:
                is_shared = True
                
        if p_file:
            pairs_to_merge.append((doc_id, f_file, p_file, is_shared))
            # Registrar el plano real utilizado para no marcarlo como huérfano
            for real_plan_id, filename in plans.items():
                if filename == p_file:
                    matched_plans.add(real_plan_id)
                    break
        else:
            missing_plans.append(doc_id)

    # Identificar planos que no fueron asignados a ningún formato
    missing_formats = sorted([k for k in plans.keys() if k not in matched_plans], key=natural_sort_key)

    # Mostrar resumen de lo que encontramos
    total_found = len(set(formats.keys()) | set(plans.keys()))
    print_info(f"Se detectaron {total_found} identificadores únicos.")
    
    if pairs_to_merge:
        print(f"\n{BOLD}Parejas completadas para intercalar (Formato ➔ Plano):{RESET}")
        for doc_id, f_file, p_file, is_shared in pairs_to_merge:
            shared_label = f" {YELLOW}(plano compartido desde base){RESET}" if is_shared else ""
            print(f"  • ID {CYAN}{doc_id:8}{RESET}: {f_file} ➔ {p_file}{shared_label}")
    
    if missing_plans:
        print()
        for doc_id in missing_plans:
            print_warning(f"El Formato '{formats[doc_id]}' no tiene un plano 'P{doc_id}.pdf' (ni plano base compatible) correspondiente.")

    if missing_formats:
        print()
        for doc_id in missing_formats:
            print_warning(f"El Plano '{plans[doc_id]}' no se utilizó porque ningún formato hace referencia a él.")

    if not pairs_to_merge:
        print_error("No se encontraron parejas completas (Formato + Plano) para intercalar.")
        sys.exit(1)

    # Nombre del archivo de salida
    output_filename = "documento_final.pdf"
    output_path = os.path.join(target_dir, output_filename)

    # Preparar la lista ordenada e intercalada de archivos a unir
    files_to_merge = []
    for doc_id, f_file, p_file, is_shared in pairs_to_merge:
        files_to_merge.append(os.path.join(target_dir, f_file))
        files_to_merge.append(os.path.join(target_dir, p_file))

    print(f"\n{BOLD}Procediendo a combinar {len(files_to_merge)} archivos...{RESET}")

    # Verificar si 'pdfunite' está disponible en el sistema
    pdfunite_path = None
    for path in ["/usr/bin/pdfunite", "pdfunite"]:
        try:
            subprocess.run([path, "-v"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            pdfunite_path = path
            break
        except FileNotFoundError:
            continue

    if pdfunite_path:
        # Usar pdfunite del sistema
        cmd = [pdfunite_path] + files_to_merge + [output_path]
        try:
            result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            if result.returncode == 0:
                print_success(f"¡Éxito! Archivo creado correctamente: {BOLD}{CYAN}{output_path}{RESET}")
            else:
                print_error(f"Error al ejecutar pdfunite: {result.stderr}")
                sys.exit(1)
        except Exception as e:
            print_error(f"Error inesperado al ejecutar pdfunite: {e}")
            sys.exit(1)
    else:
        # Intentar usar pypdf de Python como alternativa
        try:
            import pypdf
            merger = pypdf.PdfMerger()
            for f in files_to_merge:
                merger.append(f)
            merger.write(output_path)
            merger.close()
            print_success(f"¡Éxito! Archivo creado correctamente (usando librería pypdf): {BOLD}{CYAN}{output_path}{RESET}")
        except ImportError:
            print_error("No se encontró la herramienta del sistema 'pdfunite' ni la librería de Python 'pypdf'.")
            print_info("Para instalar la librería de Python, ejecuta: pip install pypdf")
            sys.exit(1)

if __name__ == "__main__":
    main()
