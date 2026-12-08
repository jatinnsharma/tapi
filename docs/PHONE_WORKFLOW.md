# Phone se Tapi pe kaam karna (code + build)

Laptop ke bina, sirf phone se Tapi pe code likhwana, build karna aur APK install karna.

## 1. Ek baar ka setup

1. **Claude Code kholo:** https://claude.ai/code (phone browser ya Claude app ka Code section)
2. **GitHub connect:** "Connect GitHub" → Authorize → Claude GitHub App install karo, "Only select repositories" me `jatinnsharma/tapi` choose karo.
   Baad me repos badalne ke liye: https://github.com/settings/installations → Claude → Configure
3. **Cloud environment:** environment selector se Default environment edit karo
   - **Network access:** Trusted (pub.dev / package registries chal jaate hain)
   - **Setup script** (optional): agar session me Flutter chahiye
     ```bash
     git clone --depth 1 -b stable https://github.com/flutter/flutter.git ~/flutter
     export PATH="$HOME/flutter/bin:$PATH"
     flutter pub get
     ```
   - **Environment variables:** secrets yahan mat rakho (environment use karne wale sabko dikhte hain). Secrets → GitHub repo Settings → Secrets and variables → Actions.
   - Docs: https://code.claude.com/docs/en/cloud-environments
4. **GitHub mobile app:** https://github.com/mobile (PR review/merge aur build status ke liye)

## 2. Roz ka flow

1. claude.ai/code me repo `tapi` select karo
2. Task likho, jaise: *"Trip album me share button add karo aur PR kholo"*
3. Permission mode **Accept edits** ya **Auto** rakho, taaki har step pe ruke nahi
4. Phone lock kar do. Session cloud me chalta rehta hai.
5. PR ready hone pe GitHub app me review karke merge karo

## 3. Build aur APK

APK build ka kaam pehle se `.github/workflows/flutter_ci.yml` karta hai. Ye har push/PR pe `main` ke against chalta hai aur ye steps karta hai:

format check → `flutter analyze` → design token check → `flutter test` → `flutter build apk --release`

**APK phone pe kaise lo:**

1. GitHub app/browser → `tapi` → **Actions** tab
2. Latest "Flutter CI" run kholo (green ✅ hona chahiye)
3. Neeche **Artifacts** me `release-apk` download karo (zip file hai)
4. Zip kholo → `app-release.apk` install karo (Android pe "Install unknown apps" allow karna padega)

> Tip: Artifacts download ke liye GitHub me logged-in browser chahiye. GitHub mobile app me na khule toh Chrome me khol lo.

**Build fail hua?** Claude ko bolo: *"Latest Flutter CI run fail ho gaya, logs dekh ke fix karo."* Wo PR pe fix push kar dega.

## 4. Kya cloud session me nahi karna

- Heavy Android/iOS builds session ke andar mat chalao. Wo GitHub Actions pe hi chalne do.
- iOS build ke liye macOS runner chahiye, abhi CI me nahi hai.

## Links

- Claude Code on the web: https://code.claude.com/docs/en/claude-code-on-the-web
- Web quickstart: https://code.claude.com/docs/en/web-quickstart
- GitHub Actions: https://docs.github.com/en/actions
