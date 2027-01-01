plugins { id("com.android.asset-pack") }
assetPack {
    packName.set("grapsee_art_04")
    dynamicDelivery { deliveryType.set("install-time") }
}
