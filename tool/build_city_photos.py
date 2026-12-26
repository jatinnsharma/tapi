"""Gives every place in assets/data/india_cities.json a photo of that place.

The list used to share 48 stock pictures between 165 places, so Dehradun
showed a hotel room and Sariska showed giraffes. Each place now has a freely
licensed photo from Wikimedia Commons: the lead picture of the Wikipedia
article about its best known sight, or a Commons file picked by eye below.

Writes `imageUrl` (960 px wide), `photoBy` (author and licence, which the
licences ask to be shown) and `photoPage` (the file's page on Commons), and a
contact sheet to look the pictures over before keeping them:

    python tool/build_city_photos.py            # look up, write the sheet
    python tool/build_city_photos.py --save     # and update the city list

No key needed. Only asks for text (JSON); the pictures themselves are loaded
by the app, or by the browser that opens build/city_photos.html.
"""

import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CITIES = os.path.join(ROOT, "assets", "data", "india_cities.json")
SHEET = os.path.join(ROOT, "build", "city_photos.html")
AGENT = "TravelDataCheck/1.0"
PAUSE = 2  # Seconds between questions, so nobody is flooded.

# Wikipedia articles whose lead picture shows the place, best first. A name
# starting with "File:" is a Commons file picked by eye.
ARTICLES = {
    "new-delhi": ["File:Humayun's Tomb Monument.jpg", "India Gate", "Humayun's Tomb"],
    "gurugram": ["DLF Cyber City", "Gurgaon"],
    "chandigarh": ["Sukhna Lake", "Rock Garden of Chandigarh", "Open Hand Monument"],
    "amritsar": ["Golden Temple"],
    "patiala": ["Qila Mubarak, Patiala", "Sheesh Mahal, Patiala", "Patiala"],
    "anandpur-sahib": ["Takht Sri Keshgarh Sahib", "Virasat-e-Khalsa", "Anandpur Sahib"],
    "kurukshetra": ["Brahma Sarovar", "Kurukshetra"],
    "srinagar": ["Dal Lake", "Srinagar"],
    "gulmarg": ["Gulmarg", "Gulmarg Gondola"],
    "pahalgam": ["Pahalgam", "Betaab Valley"],
    "sonamarg": ["Sonamarg", "Thajiwas Glacier"],
    "katra": ["Vaishno Devi Temple", "Katra, Jammu and Kashmir"],
    "leh": ["Leh Palace", "Leh", "Shanti Stupa, Ladakh"],
    "nubra-valley": ["Nubra", "Diskit Monastery", "Hunder"],
    "pangong-tso": ["File:Blue Pangong lake ladakh.jpg", "Pangong Tso"],
    "kargil": ["Kargil", "Kargil War Memorial"],
    "shimla": ["Christ Church, Shimla", "Shimla"],
    "manali": ["Manali, Himachal Pradesh", "Solang Valley", "Hidimba Devi Temple"],
    "dharamshala": ["McLeod Ganj", "Dharamshala", "Triund"],
    "kasol": ["Kasol", "Parvati Valley"],
    "spiti-valley": ["Key Monastery", "Spiti"],
    "dalhousie": ["Khajjiar", "Dalhousie, India"],
    "bir-billing": ["File:Paragliding at Bir.jpg", "Bir, Himachal Pradesh", "Bir Tibetan Colony"],
    "kasauli": ["Kasauli"],
    "tirthan-valley": ["Tirthan Valley", "Great Himalayan National Park", "Jalori Pass"],
    "kinnaur": ["Chitkul", "Kalpa, Himachal Pradesh", "Kinnaur Kailash"],
    "rishikesh": ["Ram Jhula", "Lakshman Jhula", "Rishikesh"],
    "haridwar": ["Har Ki Pauri", "Haridwar"],
    "dehradun": ["Forest Research Institute (India)", "Dehradun"],
    "mussoorie": ["Mussoorie", "Kempty Falls"],
    "nainital": ["Nainital", "Nainital Lake"],
    "auli": ["Auli, India", "Auli, Uttarakhand"],
    "corbett": ["Jim Corbett National Park"],
    "kedarnath": ["Kedarnath Temple"],
    "badrinath": ["Badrinath Temple"],
    "chopta": ["Tungnath", "Chopta, Rudraprayag"],
    "ranikhet": ["File:Fantastic view.jpg", "Ranikhet"],
    "lansdowne": ["Lansdowne, India", "Lansdowne, Uttarakhand"],
    "varanasi": ["File:Ahilya Ghat by the Ganges, Varanasi.jpg", "Dashashwamedh Ghat", "Ghats in Varanasi", "Varanasi"],
    "agra": ["Taj Mahal"],
    "lucknow": ["Bara Imambara", "Rumi Darwaza"],
    "ayodhya": ["Ram Mandir", "Ayodhya"],
    "prayagraj": ["Triveni Sangam", "Prayagraj"],
    "mathura": ["Prem Mandir, Vrindavan", "Kusum Sarovar"],
    "fatehpur-sikri": ["Buland Darwaza", "Fatehpur Sikri"],
    "sarnath": ["Dhamek Stupa", "Sarnath"],
    "bodh-gaya": ["Mahabodhi Temple"],
    "nalanda": ["Nalanda mahavihara", "Nalanda"],
    "patna": ["Golghar", "Patna"],
    "ranchi": ["Hundru Falls", "Dassam Falls", "Ranchi"],
    "jaipur": ["Hawa Mahal"],
    "udaipur": ["Lake Palace", "City Palace, Udaipur", "Lake Pichola"],
    "jodhpur": ["Mehrangarh"],
    "jaisalmer": ["Jaisalmer Fort"],
    "pushkar": ["Pushkar Lake", "Pushkar"],
    "ranthambore": ["Ranthambore National Park", "Ranthambore Fort"],
    "mount-abu": ["Nakki Lake", "Mount Abu"],
    "bikaner": ["Junagarh Fort"],
    "chittorgarh": ["Chittor Fort", "Vijaya Stambha"],
    "kumbhalgarh": ["Kumbhalgarh"],
    "ahmedabad": ["Sidi Saiyyed Mosque", "Adalaj Stepwell", "Jama Mosque, Ahmedabad"],
    "rann-of-kutch": ["File:White salt desert at Rann of Kutch.jpg", "Great Rann of Kutch", "Rann of Kutch"],
    "gir": ["Gir National Park", "Asiatic lion"],
    "dwarka": ["Dwarkadhish Temple"],
    "somnath": ["Somnath temple"],
    "statue-of-unity": ["File:Statue of Unity - View from the other bank of Narmada.jpg", "Statue of Unity"],
    "vadodara": ["Laxmi Vilas Palace, Vadodara"],
    "bhopal": ["Sanchi", "Great Stupa at Sanchi", "Taj-ul-Masajid"],
    "indore": ["Rajwada", "Lal Bagh Palace", "Indore"],
    "ujjain": ["Mahakaleshwar Jyotirlinga", "Ujjain"],
    "gwalior": ["Gwalior Fort"],
    "khajuraho": ["Kandariya Mahadeva Temple"],
    "orchha": ["Jahangir Mahal, Orchha", "Orchha", "Orchha Fort complex"],
    "jabalpur": ["Dhuandhar Falls", "Marble Rocks"],
    "kanha": ["Kanha Tiger Reserve", "Bandhavgarh National Park"],
    "pachmarhi": ["Pachmarhi", "Satpura National Park"],
    "mumbai": ["Gateway of India"],
    "pune": ["Shaniwar Wada"],
    "lonavala": ["File:Lions Point - India.jpg", "Lonavala", "Lohagad", "Karla Caves"],
    "mahabaleshwar": ["Mahabaleshwar", "Pratapgad", "Panchgani"],
    "nashik": ["Trimbakeshwar Shiva Temple", "Nashik", "Kalaram Temple"],
    "shirdi": ["File:Sai Temple Shirdi (tomb) ,2024.jpg", "Shirdi", "Shri Saibaba Sansthan Trust, Shirdi"],
    "chhatrapati-sambhajinagar": ["Kailasa Temple, Ellora", "Bibi Ka Maqbara"],
    "alibaug": ["File:Alibag Fort1.JPG", "Kolaba Fort", "Alibag"],
    "matheran": ["File:MatheranHS7.jpg", "Matheran", "Matheran Hill Railway"],
    "tarkarli": ["Sindhudurg Fort", "Tarkarli"],
    "goa-panaji": [
        "Our Lady of the Immaculate Conception Church, Goa",
        "Panaji",
        "Fontainhas, Panaji",
    ],
    "north-goa": ["Fort Aguada", "Chapora Fort", "Calangute"],
    "south-goa": ["Palolem Beach", "Colva"],
    "bengaluru": ["Vidhana Soudha", "Bangalore Palace"],
    "mysuru": ["Mysore Palace"],
    "hampi": ["File:Hampi virupaksha temple.jpg", "Vijaya Vitthala Temple", "Virupaksha Temple, Hampi", "Hampi"],
    "coorg": ["Madikeri", "Abbey Falls", "Kodagu district"],
    "gokarna": ["File:PXL 20260103 101009613 People and Beach Om Beach Gokarna, Karnataka 01.jpg", "Om Beach", "Gokarna, Karnataka"],
    "chikmagalur": ["Mullayanagiri", "Baba Budangiri"],
    "dandeli": ["File:Dandeli river rafting.jpg", "Dandeli", "Dandeli National Park"],
    "badami": ["Badami cave temples", "Pattadakal", "Badami"],
    "murudeshwar": ["File:Murudeshwar Full view.jpg", "Murudeshwara Temple", "Murdeshwar"],
    "hyderabad": ["Charminar"],
    "warangal": ["File:Kakatiya kala thoranam in Warangal fort.jpg", "Warangal Fort", "Ramappa Temple", "Thousand Pillar Temple"],
    "visakhapatnam": ["Rushikonda Beach", "Visakhapatnam"],
    "tirupati": ["Venkateswara Temple, Tirumala", "Tirumala"],
    "araku-valley": ["Araku Valley", "Borra Caves"],
    "gandikota": ["Gandikota", "Gandikota Fort"],
    "kochi": ["File:Chinese Fishing Nets Cochin.jpg", "Chinese fishing nets", "Fort Kochi"],
    "munnar": ["File:Munnar Tea Plantations-IMG 20250321 093255.jpg", "Munnar"],
    "alleppey": ["File:House Boat in morning, Alappuzha, Kerala.jpg", "Kerala backwaters", "Alappuzha"],
    "varkala": ["Varkala Beach", "Varkala"],
    "wayanad": ["Chembra Peak", "Wayanad district", "Banasura Sagar Dam"],
    "thekkady": ["Periyar National Park", "Thekkady"],
    "kovalam": ["Kovalam", "Padmanabhaswamy Temple"],
    "chennai": ["Kapaleeshwarar Temple", "Marina Beach"],
    "mahabalipuram": ["Shore Temple"],
    "madurai": ["File:Temple de Mînâkshî01.jpg", "Meenakshi Temple"],
    "rameswaram": ["Pamban Bridge", "Ramanathaswamy Temple"],
    "thanjavur": ["Brihadisvara Temple, Thanjavur"],
    "ooty": ["Ooty", "Nilgiri Mountain Railway"],
    "kodaikanal": ["Kodaikanal", "Kodaikanal Lake"],
    "kanyakumari": ["Vivekananda Rock Memorial", "Kanyakumari"],
    "pondicherry": ["Matrimandir", "Pondicherry", "Promenade Beach"],
    "kolkata": ["Victoria Memorial, Kolkata"],
    "darjeeling": ["Darjeeling", "Darjeeling Himalayan Railway"],
    "sunderbans": ["Sundarbans National Park", "Sundarbans"],
    "puri": ["Jagannath Temple, Puri"],
    "konark": ["Konark Sun Temple"],
    "bhubaneswar": ["Lingaraja Temple", "Rajarani Temple"],
    "chilika-lake": ["Chilika Lake"],
    "guwahati": ["Kamakhya Temple", "Guwahati"],
    "kaziranga": ["Kaziranga National Park", "Indian rhinoceros"],
    "majuli": ["Majuli"],
    "shillong": ["Umiam Lake", "Shillong"],
    "cherrapunji": ["Nohkalikai Falls", "Living root bridge", "Umngot River"],
    "gangtok": ["Gangtok", "Rumtek Monastery", "Lake Tsomgo"],
    "pelling": ["Pelling", "Pemayangtse Monastery", "Rabdentse"],
    "tawang": ["Tawang Monastery"],
    "ziro": ["Ziro, India", "Ziro"],
    "kohima": ["Dzüko Valley", "Kohima"],
    "loktak-lake": ["Loktak Lake"],
    "aizawl": ["File:Aizawl, Mizoram - panoramio.jpg", "Aizawl"],
    "agartala": ["Ujjayanta Palace", "Unakoti"],
    "port-blair": ["Cellular Jail"],
    "havelock-island": ["File:Kalapathar beach Havelock Island, Andaman, India.JPG", "Radhanagar Beach", "Swaraj Island"],
    "lakshadweep": ["Bangaram Atoll", "Agatti Island", "Lakshadweep"],
    "bundi": ["Taragarh Fort, Bundi", "Bundi"],
    "alwar": ["File:Siliserh Lake,Alwar 9.jpg", "Bala Quila, Alwar", "Alwar", "Sariska Tiger Reserve"],
    "mandawa": ["File:Shekhawati painted houses.jpg", "Mandawa", "Shekhawati"],
    "junagadh": ["Mahabat Maqbara", "Uparkot Fort", "Girnar"],
    "daman-diu": ["File:Diu3.jpg", "Diu Fort", "Diu, India", "Nagoa Beach"],
    "kolhapur": ["New Palace, Kolhapur", "Rankala Lake", "Panhala Fort"],
    "ratnagiri": ["Ganpatipule", "Ratnadurg", "Ratnagiri"],
    "bhandardara": ["Bhandardara", "Kalsubai", "Randha Falls"],
    "belur-halebidu": ["Hoysaleswara Temple", "Chennakeshava Temple, Belur"],
    "jog-falls": ["Jog Falls"],
    "kumarakom": ["Kumarakom", "Vembanad"],
    "bekal": ["Bekal Fort"],
    "athirappilly": ["Athirappilly Falls"],
    "trichy": ["Tiruchirapalli Rockfort", "Ranganathaswamy Temple, Srirangam"],
    "tiruvannamalai": ["Arunachalesvara Temple"],
    "kanchipuram": [
        "Kanchi Kailasanathar Temple",
        "Ekambareswarar Temple, Kanchipuram",
    ],
    "yercaud": ["Yercaud"],
    "digha": ["File:Mesmerising Mandaramani.jpg", "Digha", "Mandarmani"],
    "shantiniketan": ["Santiniketan", "Visva-Bharati University"],
    "almora": ["Kausani", "Almora"],
    "valley-of-flowers": ["Valley of Flowers National Park"],
    "palampur": ["Palampur", "Kangra Fort", "Dhauladhar"],
}


def ask(host, params):
    params = {**params, "format": "json", "formatversion": 2}
    url = f"https://{host}/w/api.php?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={"User-Agent": AGENT})
    for attempt in range(4):
        time.sleep(PAUSE)
        try:
            with urllib.request.urlopen(request, timeout=20) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            if e.code != 429 or attempt == 3:
                raise
            # Asked to slow down: wait as long as they say.
            wait = int(e.headers.get("Retry-After") or 0)
            time.sleep(min(max(wait, 30), 120))


def chunks(items, size):
    items = list(items)
    for i in range(0, len(items), size):
        yield items[i : i + size]


def lead_pictures(titles):
    """Article title -> the file name of its lead picture."""
    found = {}
    for part in chunks(sorted(set(titles)), 50):
        data = ask(
            "en.wikipedia.org",
            {
                "action": "query",
                "titles": "|".join(part),
                "redirects": 1,
                "prop": "pageimages",
                "piprop": "name",
                "pilimit": 50,
            },
        )["query"]
        ends = {}
        for step in ("normalized", "redirects"):
            for r in data.get(step, []):
                ends[r["from"]] = r["to"]
        names = {
            p["title"]: "File:" + p["pageimage"]
            for p in data["pages"]
            if p.get("pageimage")
        }
        for title in part:
            end = title
            for _ in range(3):
                end = ends.get(end, end)
            if end in names:
                found[title] = names[end].replace("_", " ")
    return found


def plain(text):
    text = html.unescape(re.sub(r"<[^>]*>", "", text or ""))
    return re.sub(r"\s+", " ", text).strip()


def file_facts(files):
    """File name -> url, author, licence, size, from Commons."""
    facts = {}
    for part in chunks(sorted(set(files)), 40):
        data = ask(
            "commons.wikimedia.org",
            {
                "action": "query",
                "titles": "|".join(part),
                "redirects": 1,
                "prop": "imageinfo",
                "iiprop": "url|mime|size|extmetadata",
                "iiextmetadatafilter": "Artist|LicenseShortName",
                "iiurlwidth": 960,
            },
        )["query"]
        ends = {}
        for step in ("normalized", "redirects"):
            for r in data.get(step, []):
                ends[r["from"]] = r["to"]
        pages = {p["title"]: p for p in data["pages"]}
        for name in part:
            end = name
            for _ in range(3):
                end = ends.get(end, end)
            page = pages.get(end)
            info = (page or {}).get("imageinfo")
            if not info:
                continue
            info = info[0]
            meta = info.get("extmetadata") or {}
            if not isinstance(meta, dict):
                meta = {}
            facts[name] = {
                "url": (info.get("thumburl") or info["url"]).split("?")[0],
                "page": info["descriptionurl"],
                "mime": info["mime"],
                "width": info["width"],
                "height": info["height"],
                "author": plain(meta.get("Artist", {}).get("value")),
                "licence": plain(meta.get("LicenseShortName", {}).get("value")),
            }
    return facts


def credit(fact):
    author = fact["author"]
    # "Unknown authorUnknown author" and long notes help nobody.
    author = re.sub(r"^(Unknown author)+$", "", author)
    if len(author) > 60:
        author = author[:57].rstrip() + "…"
    return " · ".join(p for p in (author, fact["licence"]) if p) or "Wikimedia Commons"


def main():
    cities = json.load(open(CITIES, encoding="utf-8"))
    missing = [c["id"] for c in cities if c["id"] not in ARTICLES]
    if missing:
        sys.exit(f"No article for: {missing}")
    wanted = [a for c in cities for a in ARTICLES[c["id"]]]
    leads = lead_pictures(a for a in wanted if not a.startswith("File:"))
    leads.update({a: a for a in wanted if a.startswith("File:")})
    facts = file_facts(leads.values())

    rows, none = [], []
    for c in cities:
        picks = []
        for article in ARTICLES[c["id"]]:
            fact = facts.get(leads.get(article, ""))
            if fact and fact["mime"] == "image/jpeg" and fact["width"] >= 900:
                picks.append((article, leads[article], fact))
        if not picks:
            none.append(c["id"])
            continue
        article, name, fact = picks[0]
        c["imageUrl"] = fact["url"]
        c["photoBy"] = credit(fact)
        c["photoPage"] = fact["page"]
        rows.append((c, article, name, fact, picks[1:]))

    os.makedirs(os.path.dirname(SHEET), exist_ok=True)
    with open(SHEET, "w", encoding="utf-8") as f:
        f.write(
            "<!doctype html><meta charset=utf-8><title>City photos</title>"
            "<style>body{font:12px sans-serif;margin:8px;display:grid;"
            "grid-template-columns:repeat(8,1fr);gap:8px}"
            "figure{margin:0}img{width:100%;height:120px;object-fit:cover;"
            "background:#ddd}b{font-size:13px}</style>"
        )
        for c, article, name, fact, rest in rows:
            small = re.sub(r"/\d+px-", "/330px-", fact["url"])
            f.write(
                f"<figure id='{c['id']}'><img src='{html.escape(small, True)}'>"
                f"<b>{html.escape(c['name'])}</b><br>{html.escape(article)}"
                f" · {fact['width']}×{fact['height']}</figure>"
            )
    print(f"{len(rows)} of {len(cities)} places have a photo. None for: {none}")
    print("Sheet:", SHEET)
    wide = [c["id"] for c, _, _, fact, _ in rows if fact["width"] < fact["height"]]
    print("Taller than wide:", wide)
    licences = {}
    for _, _, _, fact, _ in rows:
        licences[fact["licence"]] = licences.get(fact["licence"], 0) + 1
    print("Licences:", licences)

    if "--save" in sys.argv:
        with open(CITIES, "w", encoding="utf-8", newline="\n") as f:
            json.dump(cities, f, ensure_ascii=False, indent=2)
            f.write("\n")
        print("Saved", CITIES)


if __name__ == "__main__":
    main()
