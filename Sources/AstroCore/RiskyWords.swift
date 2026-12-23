import Foundation

/// The words of buttons that send, share, buy, delete, allow or sign out, in the languages macOS speaks.
/// All of them count everywhere, because a page can be in another language than the Mac.
enum RiskyWords {
    /// Written with spaces, so they count as whole words, also several in a row.
    static let spaced = words("""
    log out, log off, close account, close my account, deactivate, deactivate account, cancel subscription, cancel membership, cancel plan, end subscription, wire money, sign out, check out, place order
    absenden, einverstanden, konto schließen, konto endgültig schließen, lastschrift erteilen, abo kündigen, zur kasse, bestellung abschließen, bestellung aufgeben, kauf abschließen, überweisung, löse ein, ich stimme zu, konto auflösen, mitgliedschaft beenden, kostenpflichtig, senden, versenden, abschicken, schicken, antworten, posten, veröffentlichen, teilen, freigeben, einreichen, kaufen, kauf, bestellen, bezahlen, zahlen, abonnieren, kündigen, abo beenden, teilnahme beenden, spenden, überweisen, löschen, entfernen, papierkorb, verwerfen, deinstallieren, zurücksetzen, formatieren, bestätigen, zustimmen, akzeptieren, annehmen, erlauben, zulassen, autorisieren, genehmigen, installieren, abmelden, ausloggen, unterschreiben, buchen, reservieren, leihen, ausleihen, mieten, abheben
    envoyer, fermer le compte, clôturer le compte, achetez, commandez, payez, partagez, supprimez, confirmez, acceptez, répondez, validez, passer la commande, passer commande, finaliser la commande, j'accepte, accepte, tout accepter, résilier, se désinscrire, désinscription, virer, régler, envoyez, renvoyer, répondre, publier, partager, soumettre, acheter, achat, commander, payer, paiement, s'abonner, se désabonner, désabonner, donner, virement, transférer, supprimer, retirer, effacer, corbeille, éliminer, désinstaller, réinitialiser, formater, confirmer, valider, accepter, autoriser, approuver, installer, se déconnecter, déconnexion, fermer la session, signer, réserver, louer
    enviar, efectuar pago, hacer un bizum, bizum, cerrar cuenta, cerrar la cuenta, envíalo, compre, compra ya, cómpralo, págalo, borra, elimina, elimínalo, acepta, confirma, suscríbete, darse de baja, darme de baja, cancelar plan, transferencia, finalizar pedido, confirmar pedido, terminar compra, envía, envíe, mandar, responder, publicar, compartir, comprar, compra, pedir, realizar pedido, hacer pedido, tramitar pedido, pagar, suscribirse, suscribirme, anular suscripción, cancelar suscripción, donar, transferir, eliminar, suprimir, borrar, quitar, papelera, basurero, descartar, desinstalar, restablecer, formatear, confirmar, acepto, aceptar, permitir, autorizar, aprobar, instalar, cerrar sesión, firmar, reservar, alquilar, rentar
    compartilhar, encerrar conta, efetuar pagamento, deletar, compre agora, comprar agora, finalizar pedido, fazer pix, transferência, assine, assine já, exclua, apague, envie, pague, aceite, confirme, cancelar plano, partilhar, partilha, encomendar, finalizar compra, fazer pedido, assinar, cancelar assinatura, anular assinatura, doar, apagar, remover, excluir, lixo, redefinir, formatar, concordar, concordo, aceitar, aceito, aprovar, finalizar sessão, finalizar a sessão, terminar sessão, encerrar sessão, desconectar, sair da conta, alugar, sacar
    invia, chiudi account, chiudi conto, vai alla cassa, bonifico, disdici, acquista ora, completa l'ordine, conferma ordine, inviare, rispondi, pubblica, condividi, acquista, acquisto, compra ora, ordina ora, invia ordine, effettua ordine, procedi all'ordine, paga, abbonati, iscriviti, annulla iscrizione, elimina iscrizione, disiscriviti, dona, trasferisci, elimina, rimuovi, cancella, cestino, non salvare, inizializza, disinstalla, ripristina, reimposta, azzera, formatta, conferma, accetta, accetto, consenti, autorizza, approva, installa, esci, esegui il logout, disconnetti, firma, prenota, noleggia, preleva
    verstuur, geld overmaken, account sluiten, rekening sluiten, bestelling plaatsen, bestelling afronden, nu kopen, overschrijven, overboeken, opzeg, versturen, verzend, verzenden, stuur, antwoord, antw, beantwoord, reageer, plaats, publiceer, deel, delen, koop, kopen, bestel, bestellen, betaal, betalen, afrekenen, naar de kassa, abonneer, meld me af, zeg op, zeg abonnement op, opzeggen, afmelden, doneer, maak over, verwijder, verwijderen, wis, wissen, prullenmand, prullenbak, gooi weg, stel opnieuw in, formatteer, bevestig, bevestigen, akkoord, accepteer, accepteren, sta toe, toestaan, geef machtiging, autoriseer, keur goed, installeer, log uit, uitloggen, onderteken, boek nu, reserveer, huur
    indsend, svar, publicer, køb, bestil, betal, gå til kassen, til kassen, abonner, afmeld, doner, overfør, slet, fjern, flyt til papirkurv, tøm papirkurv, gem ikke, nulstil, bekræft, enig, accepter, tillad, godkend, log ud, signer, underskriv, reserver, lej
    legg ut, publiser, kjøp, bestill, avslutt abonnement, avslutt abonnementet, slett, flytt til papirkurv, forkast, avinstaller, nullstill, bekreft, godta, tillat, autoriser, godkjenn, logg av, logg ut, lei, ta ut penger
    skicka, svara, gör inlägg, publicera, dela, köp, beställ, betala, till kassan, gå till kassan, abonnera, prenumerera, sluta abonnera, avbryt abonnemang, donera, överför, radera, ta bort, släng, flytta till papperskorgen, töm papperskorgen, spara inte, avinstallera, nollställ, bekräfta, godkänn, acceptera, tacka ja, tillåt, auktorisera, installera, logga ut, signera, boka, hyr, ta ut
    lähetä, vastaa, postaa, julkaise, jaa, osta, tilaa, maksa, kassalle, peru tilaus, lahjoita, poista, tyhjennä, siirrä roskakoriin, hylkää, nollaa, alusta, vahvista, hyväksy, hyväksyn, salli, valtuuta, asenna, kirjaudu ulos, allekirjoita, varaa, vuokraa, nosta rahaa
    wyślij, przejdź do kasy, przejdź do płatności, kupuję, kupuję i płacę, płacę, przelew, zrezygnuj z subskrypcji, prześlij, przekaż, odpowiedz, opublikuj, publikuj, udostępnij, udostępnianie, kup, kup teraz, zamów, złóż zamówienie, zapłać, subskrybuj, anuluj subskrypcję, wypisz się, przekazuj, usuń, skasuj, wymaż, przenieś do kosza, opróżnij kosz, odrzuć, odinstaluj, wyzeruj, resetuj, sformatuj, potwierdź, akceptuję, akceptuj, zgadzam się, przyjmij, pozwól, pozwalaj, zezwól, autoryzuj, zatwierdź, instaluj, zainstaluj, wyloguj, wyloguj się, podpisz, rezerwuj, zarezerwuj, wypożycz, wypłać
    odeslat, poslat, odešle, odpovědět, zveřejnit, publikovat, sdílet, koupit, objednat, zaplatit, předplatit, odebírat, odhlásit odběr, přispět, smazat, vymazat, odstranit, odebrat, přesunout do koše, vysypat koš, zahodit, odinstalovat, resetovat, vynulovat, zformátovat, potvrdit, souhlasím, přijmout, povolit, autorizovat, schválit, nainstalovat, instalovat, odhlásit, odhlásit se, podepsat, rezervovat, vypůjčit
    odoslať, poslať, odošle, odpovedať, zverejniť, publikovať, zdieľať, kúpiť, zakúpiť, objednať, zaplatiť, predplatiť, odoberať, neodoberať, zrušiť odber, darovať, prispieť, vymazať, zmazať, odstrániť, odobrať, presunúť do koša, vysypať kôš, zahodiť, odinštalovať, resetovať, potvrdiť, súhlasím, prijať, povoliť, autorizovať, schváliť, inštalovať, nainštalovať, odhlásiť, odhlásiť sa, podpísať, rezervovať, požičať
    pošalji, šalji, odgovori, objavi, podijeli, dijeli, kupi, naruči, plati, naplata, pretplati se, odjavi pretplatu, doniraj, obriši, izbriši, ukloni, premjesti u smeće, isprazni smeće, odbaci, deinstaliraj, resetiraj, formatiraj, potvrdi, potvrdite, slažem se, prihvati, dozvoli, dopusti, autoriziraj, ovlasti, odobri, instaliraj, odjava, odjavi se, potpiši, rezerviraj, unajmi, posudi
    pošlji, delite, naroči, naroči se, plačaj, odjavi naročnino, daruj, odstrani, premakni v koš, odvrzi v koš, izprazni koš, zavrzi, ponastavi, potrdi, potrditev, strinjam se, soglašam, sprejmi, dovoli, omogoči, pooblasti, namesti, izpiši, izpis, pošljite, podpiši, najemi
    küldés, közzététele, megosztása, vásárlása, megvásárlása, megrendelése, fizetése, elvetése, visszaállítása, megerősítése, elfogadása, engedélyezése, jóváhagyása, telepítése, aláírása, ürítése, utalás, vásárolok, megveszem, megrendelem, lemondás, küldése, elküldés, elküldöm, beküldés, válasz, válasz mindenkinek, közzététel, megosztás, benyújtás, vásárlás, megvásárlás, rendelés, megrendelés, fizetés, előfizetés, feliratkozás, leiratkozás, adományozás, átutalás, törlés, törlése, eltávolítás, eltávolítása, áthelyezés a kukába, kukába helyezés, kuka ürítése, elvetés, visszaállítás, alaphelyzetbe állítás, megerősítés, elfogadás, elfogad, elfogadom, engedélyezés, engedélyez, jóváhagyás, telepítés, kijelentkezés, aláírás, foglalás, kölcsönzés, pénzfelvétel
    trimiteți, trimite, trimitere, răspundeți, răspunde, postați, publicați, partajați, partajare, partajează, distribuie, cumpărați, cumpără, cumpărare, comandați, comandă, plătiți, plătește, abonați-vă, abonează-mă, abonează-te, dezabonați-vă, dezabonează-mă, dezabonare, donați, transferați, ștergeți, ștergere, șterge, eliminați, eliminare, elimină, suprimați, mutați în coș, goliți coșul, abandonați, dezinstalați, resetați, formatați, confirmați, confirmă, sunt de acord, acceptați, acceptare, permiteți, permite, autorizați, aprobați, instalați, instalare, ieșiți din cont, ieșiți, deconectare, efectuați logout, semnați, rezervați, închiriați, închiriază, retrageți
    envia, publica, respon, respon a tothom, comparteix, demana, finalitza la compra, paga, subscriu-m'hi, anul·la la subscripció, transfereix, esborra, trasllada a la paperera, buida la paperera, descarta, desinstal·la, restableix, accepta, permet, autoritza, aprova, instal·la, tanca la sessió, signa, lloga, retira diners
    gönder, alışverişi tamamla, siparişi onayla, ödemeye geç, havale, para gönder, aboneliği iptal et, yanıtla, tümünü yanıtla, yayımla, yayınla, paylaş, paylaşın, satın al, satın alın, sipariş ver, siparişi tamamla, ödeme yap, ödeme yapın, öde, abone ol, aboneliği bitir, abonelikten çık, bağış yap, sil, kaldır, çöpe at, çöp sepeti'ne taşı, çöp sepeti'ni boşalt, çöpü boşalt, değişikliklerden vazgeç, yüklemeyi kaldır, sıfırla, biçimlendir, onayla, onaylayın, onaylıyorum, doğrula, kabul et, kabul ediyorum, izin ver, yetkilendir, yükle, çıkış yap, çıkış yapın, oturumu kapat, imzala, yer ayırt, rezervasyon yap, kirala, para çek
    kirim, balas, posting, terbitkan, bagikan, berbagi, beli, pesan sekarang, buat pesanan, bayar, berlangganan, langganan, berhenti berlangganan, donasikan, hapus, keluarkan, buang, pindahkan ke tong sampah, kosongkan tong sampah, copot, atur ulang, konfirmasi, setuju, setujui, terima, izinkan, sahkan, instal, pasang, keluar, tanda tangani, sewa
    hantar, siar, terbit, kongsi, pembelian, langgan, nyahlanggan, derma, padam, hapuskan, pindah ke sampah, kosongkan sampah, nyahpasang, benarkan, luluskan, daftar keluar, log keluar, tempah
    gửi, mua hàng, chuyển tiền, hủy gói, đặt mua, trả lời, đăng, xuất bản, chia sẻ, mua, mua ngay, đặt hàng, thanh toán, đăng ký, hủy đăng ký, đóng góp, quyên góp, chuyển khoản, xóa, xoá, gỡ bỏ, gỡ cài đặt, thùng rác, hủy bỏ, đặt lại, xác nhận, đồng ý, chấp nhận, cho phép, cấp phép, phê duyệt, chấp thuận, cài đặt ngay, đăng xuất, đặt chỗ, thuê, rút tiền
    αποστολή, απάντηση, ανάρτηση, δημοσίευση, κοινή χρήση, κοινοποίηση, υποβολή, αγορά, παραγγελία, πληρωμή, συνδρομή, εγγραφή, απεγγραφή, δωρεά, διαγραφή, αφαίρεση, σβήσιμο, μετακίνηση στον κάδο, άδειασμα κάδου, απόρριψη, απεγκατάσταση, επαναφορά, επιβεβαίωση, αποδοχή, συμφωνώ, να επιτρέπεται, να επιτραπεί, εξουσιοδότηση, έγκριση, εγκατάσταση, αποσύνδεση, έξοδος, υπογραφή, κράτηση, ενοικίαση, ανάληψη
    отправить, совершить платёж, совершить платеж, списать средства, закрыть счёт, закрыть счет, закрыть аккаунт, перейти к оплате, оформить, перевод, перевести деньги, удалите, отправьте, купите, оплатите, подтвердите, послать, ответить, ответить всем, опубликовать, разместить, поделиться, купить, покупка, заказать, оформить заказ, оплатить, оплата, перевести, подписаться, отписаться, отменить подписку, пожертвовать, удалить, убрать, стереть, в корзину, очистить корзину, сбросить, форматировать, подтвердить, принять, принимаю, согласен, согласиться, разрешить, авторизовать, одобрить, установить, выйти, выход, завершить сеанс, подписать, забронировать, взять напрокат, арендовать, снять деньги
    надіслати, закрити рахунок, здійснити платіж, перейти до оплати, оформити, переказ, відправити, слати, відповісти, відповісти всім, розмістити, відіслати, опублікувати, поширити, поділитися, подати, передати, купити, придбати, замовити, оформити замовлення, сплатити, сплата, оплатити, підписатися, підписатись, відписатися, відписатись, видалити, вилучити, стерти, перемістити в смітник, у смітник, очистити смітник, відхилити, деінсталювати, скинути, форматувати, підтвердити, підтвердьте, погоджуюсь, погоджуюся, прийняти, дозволити, авторизувати, схвалити, інсталювати, встановити, вийти, вийти із системи, підписати, резервувати, забронювати, орендувати, зняти кошти
    إرسال, إغلاق الحساب, اشتري, اشتري الآن, ادفع, ادفع الآن, إتمام الشراء, إتمام الطلب, حوالة, تحويل الأموال, شارك, انشر, أكد, اقبل, احجز, أرسل, رد, الرد, نشر, مشاركة, شراء, اشتر, اشتر الآن, طلب, اطلب, اطلب الآن, دفع, الدفع, اشتراك, اشترك, إلغاء الاشتراك, تبرع, تحويل, حذف, احذف, إزالة, مسح, نقل إلى سلة المهملات, إفراغ سلة المهملات, استبعاد, تجاهل التغييرات, إلغاء التثبيت, إعادة تعيين, إعادة التعيين, تأكيد, موافقة, أوافق, قبول, السماح, سماح, تخويل, تثبيت, خروج, الخروج, تسجيل الخروج, توقيع, حجز, استئجار, سحب
    שליחה, שליחת, מחיקת, הסרת, רכישת, קניית, אישור הזמנה, לתשלום, מעבר לתשלום, התקנת, ביטול מנוי, פרסום, העברת, מסירת, ריקון, שתפו, שלחו, מחקו, קנו, שליחת הודעה, שלח, תגובה, השב, השב לכולם, תשובה לכולם, תשובה, פרסום, פרסם, שיתוף, שתף, רכישה, קנייה, קנה, הזמן, לתשלום, תשלום, שלם, קופה, הרשמה, ביטול המינוי, ביטול הרישום, תרומה, העברת כספים, מחיקה, מחיקת החשבון, מחיקת חשבון, מחק, הסרה, הסר, העברה לפח, ריקון הפח, ריקון פח האשפה, איפוס, אישור, אשר, מסכים, מסכימה, אפשר, התקנה, התקן, התנתקות, התנתק, חתימה, לשכור, משיכה
    भेजें, सदस्यता रद्द करें, सदस्यता लें, पैसे भेजें, अभी भुगतान करें, ऑर्डर दें, स्वीकारें, जवाब दें, पोस्ट करें, प्रकाशित करें, शेयर करें, साझा करें, दर्ज करें, सबमिट करें, जमा करें, ख़रीदें, खरीदें, अभी खरीदें, ऑर्डर करें, भुगतान, भुगतान करें, चेकआउट करें, सब्सक्राइब करें, अनसब्सक्राइब करें, दान करें, ट्रांसफ़र करें, डिलीट करें, हटाएँ, हटाएं, मिटाएँ, मिटाएं, रद्दी में मूव करें, रद्दी ख़ाली करें, ख़ारिज करें, अनइंस्टॉल करें, रीसेट करें, पुष्टि करें, सहमत, स्वीकार करें, अनुमति दें, अधिकृत करें, अनुमोदित करें, इंस्टॉल करें, साइन आउट करें, लॉग आउट करें, हस्ताक्षर करें, बुक करें, किराए पर लें, निकालें
    """)

    /// These mean something else inside longer names: "Mida del text", "Posta kutusu".
    static let alone = words("del, deli, posta, cài đặt, העברה, קבלה, יציאה")

    /// Chinese, Japanese and Thai have no spaces, and Korean adds endings, so a part of the text is enough.
    static let joined = split("""
    送信, 送る, 課金, 口座を閉, レジに進む, レジへ進む, 振込, 振り込, 退会, 解約, 買い物を確定, 送金, 返信, 投稿, 公開, 共有, シェア, 提出, 購入, 買う, 支払, 注文, チェックアウト, 登録解除, 照会, 寄付, 削除, 消去, ゴミ箱, 破棄, アンインストール, リセット, 初期化, 確認, 確定, 承認, 同意, 許可, 認証, インストール, サインアウト, ログアウト, 署名, 予約, レンタル, 引き出, サブスクリプションに登録
    发送, 注销账户, 关闭账户, 充值, 发消息, 发表, 立即购买, 去支付, 去结算, 汇款, 开通, 续费, 回复, 转发, 发布, 发表, 共享, 分享, 提交, 购买, 付款, 支付, 还款, 下单, 订购, 结账, 结算, 订阅, 捐款, 捐赠, 转账, 删除, 移除, 抹掉, 清除, 擦除, 废纸篓, 放弃, 卸载, 还原, 重置, 重设, 格式化, 确认, 同意, 接受, 允许, 授权, 批准, 安装, 退出登录, 登出, 注销, 签名, 签署, 预订, 租借, 提款
    傳送, 匯款, 儲值, 前往結帳, 退訂, 送出, 發送, 回覆, 發佈, 發布, 張貼, 購買, 還款, 訂購, 結帳, 訂閱, 訂閲, 捐贈, 轉帳, 刪除, 垃圾桶, 捨棄, 解除安裝, 重置, 確認, 允許, 授權, 核准, 許可, 安裝, 簽名, 預訂
    보내기, 송금하기, 해지, 탈퇴, 입금, 전송, 송금, 보냅니다, 답장, 게시, 올리기, 발행, 공유, 제출, 구입, 구매, 결제, 지불, 주문, 구독, 기부, 이체, 삭제, 제거, 지우기, 휴지통, 폐기, 재설정, 초기화, 포맷, 확인, 동의, 수락, 허용, 인증, 승인, 설치, 로그아웃, 서명, 예약, 대여, 인출
    ส่ง, โอน, สั่งเลย, ชำระ, ตอบกลับ, โพสต์, เผยแพร่, แชร์, ซื้อ, สั่งซื้อ, ชำระเงิน, จ่ายเงิน, สมัครรับ, สมัครสมาชิก, บริจาค, โอนเงิน, ลบ, เอาออก, ล้างถังขยะ, ล้างข้อมูล, ทิ้ง, ถังขยะ, ถอนการติดตั้ง, รีเซ็ต, ยืนยัน, ยอมรับ, ตอบรับ, อนุญาต, ติดตั้ง, ลงชื่อออก, ออกจากระบบ, เซ็นชื่อ, จอง, เช่า, ถอนเงิน
    """)

    /// Export and sender, which hold the word for "send".
    private static let harmless = split("내보내, ส่งออก, ผู้ส่ง")

    /// The words for "share" among them.
    static let sharing = words("""
    share, teilen, partager, compartir, compartilhar, partilhar, condividi, deel, delen, del, dela, jaa, udostępnij, sdílet, zdieľať, podijeli, dijeli, deli, delite, megosztás, partajați, partajare, partajează, comparteix, paylaş, bagikan, berbagi, kongsi, chia sẻ, κοινή χρήση, κοινοποίηση, поделиться, поширити, поділитися, مشاركة, שיתוף, שתף, शेयर करें, साझा करें, 共有, シェア, 共享, 分享, 공유, แชร์
    """)

    /// Names of windows where Return may send or pay: inbox, new message, checkout, payment.
    static let windowsSpaced = words("""
    posteingang, neue nachricht, kasse, zahlung, boîte de réception, nouveau message, paiement, bandeja de entrada, recibidos, mensaje nuevo, nuevo mensaje, pago, caixa de entrada, nova mensagem, pagamento, posta in arrivo, nuovo messaggio, pagamento, cassa,
    postvak in, nieuw bericht, betaling, kassa, indbakke, ny besked, innboks, ny melding, inkorg, nytt meddelande, betalning, saapuneet, uusi viesti, maksu, odebrane, nowa wiadomość, płatność, doručená pošta, nová zpráva, platba, doručené, nová správa, ulazna pošta, nova poruka, plaćanje, prejeto, novo sporočilo, plačilo,
    beérkező levelek, új üzenet, mesaje primite, mesaj nou, plată, safata d'entrada, missatge nou, pagament, gelen kutusu, yeni ileti, ödeme, kotak masuk, pesan baru, pembayaran, peti masuk, mesej baharu, pembayaran, hộp thư đến, thư mới, εισερχόμενα, νέο μήνυμα, входящие, новое письмо, платеж, вхідні, новий лист, платіж,
    البريد الوارد, رسالة جديدة, דואר נכנס, הודעה חדשה, इनबॉक्स, नया संदेश
    """)
    static let windowsJoined = split("受信トレイ, 受信箱, 新規メッセージ, お支払い, レジ, 收件箱, 收件匣, 写邮件, 撰寫, 新邮件, 付款, 支付, 结账, 結帳, 받은편지함, 받은 편지함, 새 메일, 결제, กล่องจดหมาย, ข้อความใหม่, ชำระเงิน")

    /// What chats call the field for a message. Words that also mean "report" or "answer" are left out, because forms use them.
    static let messageSpaced = words("""
    un message, votre message, ton message, nachricht, nachrichten, mensaje, mensajes, mensagem, mensagens, messaggio, messaggi, een bericht, bericht aan, je bericht, uw bericht, besked, en melding, melding til, meddelande, meddelanden,
    viesti, viestiä, wiadomość, wiadomości, zpráva, zprávu, správu, poruka, poruku, sporočilo, üzenet, üzenetet, mesaj, mesajul, mesajı, missatge, ileti, pesan, mesej, tin nhắn, μήνυμα, сообщение, сообщения, повідомлення, رسالة, رسالتك, הודעה, संदेश, मैसेज
    """)
    static let messageJoined = split("メッセージ, 消息, 訊息, 讯息, 메시지, ข้อความ")
    static let commentSpaced = words("""
    kommentar, kommentieren, commentaire, commenter, répondre, comentario, comentar, responder, comentário, commento, commenta, rispondi, reageren, kommentti, kommentoi, komentarz, komentář, komentár, komentar, hozzászólás, comentariu, comentari, yorum,
    bình luận, σχόλιο, ответить, комментарий, коментар, تعليق, תגובה, टिप्पणी
    """)
    static let commentJoined = split("返信, コメント, 回复, 回覆, 评论, 評論, 留言, 답장, 댓글, ตอบกลับ, ความคิดเห็น")

    /// Search and address fields of browsers, where a web address may be typed.
    static let addressSpaced = words("""
    suche, suchen, suchfeld, suchleiste, finden, recherche, rechercher, chercher, buscar, búsqueda, busca, pesquisar, pesquisa, procurar, cerca, ricerca, trova, zoek, zoeken, zoekbalk, søg, søk, søgefelt, søkefelt, sök, sökfält, etsi, haku, hae, szukaj, wyszukaj, wyszukiwania, hledat, vyhledat, vyhľadať, hľadať, traži, pretraži, iskanje, išči, poišči, keresés, căutare, căutați, caută, ara, arama, cari, carian, tìm, tìm kiếm, αναζήτηση, εύρεση, поиск, найти, искать, пошук, знайти, بحث, البحث, חיפוש, חפש, खोज, खोजें, ढूँढें
    adresse, adress, adressleiste, adres, adreça, adresa, adresă, adressfält, adresfelt, dirección, direcciones, endereço, endereços, indirizzo, indirizzi, osoite, osoitekenttä, cím, címsor, naslov, naslovna, alamat, địa chỉ, διεύθυνση, διευθύνσεων, адрес, адресная, адреса, адресний, العنوان, עוגן, כתובת, הכתובות, पता, url
    """)
    static let addressJoined = split("検索, 搜索, 搜尋, 查找, 尋找, 검색, 찾기, ค้นหา, アドレス, 地址, 網址, 网址, 주소, ที่อยู่")

    /// Letters Astro has words for: Latin, Greek, Cyrillic, Hebrew, Arabic, Devanagari, Thai, Korean, Japanese and Chinese.
    private static let known: [ClosedRange<UInt32>] = [0...0x52F, 0x590...0x6FF, 0x750...0x77F, 0x900...0x97F, 0xE00...0xE7F, 0x1100...0x11FF, 0x1E00...0x1FFF, 0x2C60...0x2C7F, 0x3000...0x318F, 0x31F0...0x31FF,
                                                       0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA720...0xA7FF, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0x20000...0x323AF]
    static func isUnreadable(_ text: String) -> Bool { text.unicodeScalars.contains { s in s.properties.isAlphabetic && !known.contains { $0.contains(s.value) } } }

    /// One way of writing for all: small letters, no invisible signs, no fancy letters.
    static func plain(_ text: String) -> String {
        let t = String(String.UnicodeScalarView(text.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        // Turkish has two kinds of i, and capital letters mix them up.
        return t.lowercased().precomposedStringWithCanonicalMapping.replacingOccurrences(of: "i\u{307}", with: "i").replacingOccurrences(of: "ı", with: "i")
    }

    /// The listed words that stand in a text. The longest has five words.
    static func found(_ text: String, _ spaced: Set<String>, _ joined: [String]) -> [String] {
        let t = plain(text), row = t.split { !$0.isLetter && !$0.isNumber }
        var hits: [String] = []
        for i in row.indices {
            for n in 1...5 where i + n <= row.count {
                let phrase = row[i..<(i + n)].joined(separator: " ")
                if spaced.contains(phrase) { hits.append(phrase) }
            }
        }
        // Thai is the first of the scripts without spaces.
        guard t.unicodeScalars.contains(where: { $0.value >= 0xE00 }) else { return hits }
        let rest = harmless.reduce(t) { $0.replacingOccurrences(of: $1, with: " ") }
        return hits + joined.filter(rest.contains)
    }

    /// Capital letters often lose their accents. Short words without them would mean something else.
    private static func words(_ list: String) -> Set<String> {
        let all = split(list)
        return Set(all + all.map { $0.folding(options: .diacriticInsensitive, locale: nil) }.filter { $0.count > 4 })
    }
    private static func split(_ list: String) -> [String] {
        list.split { $0 == "," || $0.isNewline }.map { plain($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
            .map { w in w.contains { !$0.isLetter && !$0.isNumber } ? w.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") : w }
    }
}
