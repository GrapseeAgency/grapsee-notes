plugins { id("com.android.asset-pack") }
assetPack {
    packName.set("grapsee_art_01")
    dynamicDelivery { deliveryType.set("install-time") }
}
