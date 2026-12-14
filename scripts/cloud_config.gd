extends RefCounted
class_name CloudConfig
## Fill these in from your Supabase project: Project Settings -> API Keys / Data API.
## The publishable key is designed to ship inside a game; never put a secret key here.
## Leave them empty to run the game offline (local saves only).

const SUPABASE_URL := "https://aotkvsyzgyptszjsdsoc.supabase.co"
const SUPABASE_PUBLISHABLE_KEY := "sb_publishable_Wps2kCCn6f9IEgBfyesH3Q_jiOOhk7m"    # starts with "sb_publishable_"

## Players only type a username; Supabase needs an email, so the game makes one up
## (no mail is ever sent; "Confirm email" must be OFF in Supabase).
const EMAIL_DOMAIN := "players.ghouls-of-svalbard.game"
