/* =====================================================================
   MH – NASTAVENIE PRIPOJENIA K SUPABASE
   Hodnoty nájdeš v Supabase: Project Settings → API (alebo „Connect“).
   - SUPABASE_URL      = Project URL       (napr. https://abcdefgh.supabase.co)
   - SUPABASE_ANON_KEY = anon / public key (dlhý reťazec začínajúci „eyJ…“
                         alebo nový „sb_publishable_…“)
   Tento kľúč je verejný – môže byť na webe. NIKDY sem nedávaj „service_role“ kľúč!
   Bez týchto hodnôt web nenačíta projekty, texty ani ponuky práce.
   ===================================================================== */
window.MH_CONFIG = {
  SUPABASE_URL: 'https://lxyeetmdexjovxjthbdz.supabase.co',
  SUPABASE_ANON_KEY: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imx4eWVldG1kZXhqb3Z4anRoYmR6Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTczMjY2OTYsImV4cCI6MjExMjkwMjY5Nn0.kEpd98YssXG4WLoSKtXTTsYcukrylSEd-ZxzcTjhhfM',
  BUCKET: 'fotky'
};
