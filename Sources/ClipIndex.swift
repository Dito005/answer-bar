import CryptoKit
import Foundation

// Fingerprints refer to decoded 24 kHz mono excerpts, independent of the question or option ordering.
enum ClipIndex {
    static func lookup(_ clip: TabAudio.Clip) -> String? {
        guard let bytes = Data(base64Encoded:clip.data) else {return nil}
        let key = SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        if let full=library[key] {return full}
        return excerpt(bytes)
    }

    // Match a trimmed copy only after multiple blocks align at a consistent offset.
    // Preserve a distinction between this and identification of an unfamiliar track.
    private static func excerpt(_ bytes:Data) -> String? {
        let count=(bytes.count-44)/2
        guard count>=72000 else{return nil}
        let power=(0..<1024).reduce(UInt64(1)){v,_ in v &* 257}
        let index: Int? = bytes.withUnsafeBytes { (ptr:UnsafeRawBufferPointer) -> Int? in
            let samples=ptr.bindMemory(to:UInt16.self)
            var hash:UInt64=0
            var votes=[Int:Int]()
            for n in 0..<count {
                hash=(hash &* 257) &+ UInt64(samples[22+n])
                if n>=1024 {hash=hash &- (UInt64(samples[22+n-1024]) &* power)}
                guard n>=1023,let hit=landmarks[hash] else{continue}
                let (id,position)=hit
                let offset=position-(n-1023)
                guard offset>=0 && offset+count<=lengths[id] else{continue}
                let vote=id*3000000+offset
                votes[vote,default:0]+=1
                if votes[vote]! >= max(5,count/12000-1) {return id}
            }
            return nil
        }
        guard let index,let info=library[keys[index]] else{return nil}
        return "Aligned excerpt · "+info
    }
    private static let library = [
        "e65005ca2b5de8a1a30fc617e0e76b080dbf5169ec03070f0876aef716a0c1ae": "Downhearted Blues | Bessie Smith (Columbia, 1923); piano Clarence Williams; music Lovie Austin, words Alberta Hunter.",
        "01d82a7fc6e0c04a772dab082afa725a1e1862fcdb8bc0d1b81e0fa6e27b500c": "Crazy Blues | Mamie Smith (1920), composed by Perry Bradford.",
        "472c02bf905a2b9b9aeb00434992e7b4756b3546cc38d099cc5e89e90c18002a": "Over There | Enrico Caruso (1918), composed by George M. Cohan.",
        "54ae3cfb5b4728f7cabbd3cf4f44c12c96e54fb37eada314c2124817def3447d": "Livery Stable Blues | Original Dixieland Jazz Band (1917). Includes clarinet, cornet, trombone, piano and traps.",
        "93ffd51a8b30dbc43ecbd07466ac1111e04decf54eca3f9eb455d218db3cc9a5": "Tea for Two | Marion Harris (1924). Vincent Youmans and Irving Caesar.",
        "b3e481df6a94a5635311c89ecd6785e1a8149755369aeeda9461690e209bb9c3": "Rhapsody in Blue | Gershwin and Paul Whiteman’s orchestra (1924). Opening clarinet glissando.",
        "34f2ae921c63d96ec0da65dc5df4466ca580124b6d52fd4bb86c084f761c1901": "Ah vous dirai-je, maman | Mozart K. 265 instrumental study, synthesized tenor saxophone.",
        "7c1846e7c69c46872c1ed6dab2d8a6394a461285ffef915e2398bdef20c9d303": "Aura Lee | George R. Poulton, instrumental piano study of the original 1861 melody. Distinct from Elvis Presley’s Love Me Tender (1956).",
        "af518f15a51108bc78127c1ef8b8883c62201cebb5829c2969a7bc81f1353eb9": "Minuet in G major | Christian Petzold, harpsichord study. Related release: The Toys, A Lover’s Concerto (1965), written and produced by Sandy Linzer and Denny Randell.",
        "65b8fd4820ba992477b29611bd9ae4e308ffdc0dd484ed08ad6ac8be2e3dbf3c": "Symphony No. 5 | Beethoven, opening, synthesized strings. Later disco adaptation A Fifth of Beethoven by Walter Murphy and the Big Apple Band (1976).",
        "9543fa78902f823c77ac897303cf248e0fcc65fe513745e040ed01eb95b1b307": "It Had to Be You | Marion Harris with Phil Ohman (1924). Harry Connick Jr. recorded a separate version for When Harry Met Sally… (1989).",
        "cd5636e3c0006a28775338bc3fac91a905b80f86787bc40cd6f6a90b8d9f1b77": "Canon in D | Johann Pachelbel, instrumental violin study. Related release: Coolio featuring 40 Thevz, C U When U Get There (1997).",
        "c88e70bbf7158cd22f28f7dbe31620bf51ffe5bd996d32fd2a0093fe036d1774": "Prelude in C major, BWV 846 | J. S. Bach, instrumental study, synthesized piano.",
        "19a9b80810f98a9e51db7b855ca9bfa6a20e66bafb0d2b38f83949e9d56552e8": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized flute.",
        "c622fd74150b6a802b62bc3a45181fa218f843e0acde11638731883348f14e8d": "Prelude in C major, BWV 846 | J. S. Bach, instrumental study, synthesized violin.",
        "b6eb2703a028a892be49cafcf135c588a56d6dd63435832b458d1710f65131ac": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized trumpet.",
        "035ab3668cd84410060c0fef5a1bdf617ecd488190c2d06791fabc9f8d8de847": "Prelude in C major, BWV 846 | J. S. Bach, instrumental study, synthesized piano.",
        "70b81b9d112df377f40ddcfe1b6c4b5848733c00e16aadd3515611846b1e06a7": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized guitar.",
        "baef36f65b02eeea064b3bb2a3aa7e4ea75ab348ccda88c2940553cebff413ee": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized cello.",
        "2c4d984edda8832e002a91ee35f18c7ee3efe6cc9ff5396b53dcb7c2f9767eef": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized vibraphone.",
        "8f12d876e6c928d182b4a4ec094c69a229d06df2889267858e3003f85ef2788c": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized oboe.",
        "64c2a2a4f11cb7f7ec4d5bd791b6ac66af982e26844058676fa257a49e6bdb66": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized harp.",
        "398fd533183b8139289f48fe2e07eaac16d1633159e962d6143ccb3ec89b8eef": "Ah vous dirai-je, maman | Mozart K. 265, instrumental study, synthesized trombone."
    ]
    private static let keys = ["e65005ca2b5de8a1a30fc617e0e76b080dbf5169ec03070f0876aef716a0c1ae", "01d82a7fc6e0c04a772dab082afa725a1e1862fcdb8bc0d1b81e0fa6e27b500c", "472c02bf905a2b9b9aeb00434992e7b4756b3546cc38d099cc5e89e90c18002a", "54ae3cfb5b4728f7cabbd3cf4f44c12c96e54fb37eada314c2124817def3447d", "93ffd51a8b30dbc43ecbd07466ac1111e04decf54eca3f9eb455d218db3cc9a5", "b3e481df6a94a5635311c89ecd6785e1a8149755369aeeda9461690e209bb9c3", "34f2ae921c63d96ec0da65dc5df4466ca580124b6d52fd4bb86c084f761c1901", "7c1846e7c69c46872c1ed6dab2d8a6394a461285ffef915e2398bdef20c9d303", "af518f15a51108bc78127c1ef8b8883c62201cebb5829c2969a7bc81f1353eb9", "65b8fd4820ba992477b29611bd9ae4e308ffdc0dd484ed08ad6ac8be2e3dbf3c", "9543fa78902f823c77ac897303cf248e0fcc65fe513745e040ed01eb95b1b307", "cd5636e3c0006a28775338bc3fac91a905b80f86787bc40cd6f6a90b8d9f1b77", "c88e70bbf7158cd22f28f7dbe31620bf51ffe5bd996d32fd2a0093fe036d1774", "19a9b80810f98a9e51db7b855ca9bfa6a20e66bafb0d2b38f83949e9d56552e8", "c622fd74150b6a802b62bc3a45181fa218f843e0acde11638731883348f14e8d", "b6eb2703a028a892be49cafcf135c588a56d6dd63435832b458d1710f65131ac", "035ab3668cd84410060c0fef5a1bdf617ecd488190c2d06791fabc9f8d8de847", "70b81b9d112df377f40ddcfe1b6c4b5848733c00e16aadd3515611846b1e06a7", "baef36f65b02eeea064b3bb2a3aa7e4ea75ab348ccda88c2940553cebff413ee", "2c4d984edda8832e002a91ee35f18c7ee3efe6cc9ff5396b53dcb7c2f9767eef", "8f12d876e6c928d182b4a4ec094c69a229d06df2889267858e3003f85ef2788c", "64c2a2a4f11cb7f7ec4d5bd791b6ac66af982e26844058676fa257a49e6bdb66", "398fd533183b8139289f48fe2e07eaac16d1633159e962d6143ccb3ec89b8eef"]
    private static let lengths = [528000, 528000, 528000, 528000, 528000, 528000, 203413, 265524, 355124, 178932, 528000, 338667, 140160, 170411, 140160, 203413, 271069, 175113, 170411, 203413, 203413, 175113, 170411]
    private static let landmarks:[UInt64:(Int,Int)] = {
        var table=[UInt64:(Int,Int)]()
        for line in """
        e8113d58383a23c 0 0
        4f676f94c90dff3b 0 12000
        8921079807674f3 0 24000
        71a18656ac079d0a 0 36000
        6e4cb1819d6a9647 0 48000
        702256875140053b 0 60000
        de46b71da01a7c41 0 72000
        97e8ac4934a2db95 0 84000
        b550f7b38f762a3d 0 96000
        72f31d0c688066c9 0 108000
        71e5d99bc3053487 0 120000
        e1d9d3351b6c69a8 0 132000
        bad52024a88f80d6 0 144000
        4dd98c0a6fe482fb 0 156000
        cb85b1e58acd41dd 0 168000
        327b9fb94a79155e 0 180000
        4699ac53b4315f71 0 192000
        764d4107887c1fb 0 204000
        6c4aadd0967f5e00 0 216000
        3fcd428102f032ed 0 228000
        2cbdfb0af8c96020 0 240000
        dcfe1373743c1278 0 252000
        7b0b27eef8c28957 0 264000
        ef51c3762e8b015 0 276000
        a70e99176248f468 0 288000
        f062d1b6bf5141f1 0 300000
        c08e821213004443 0 312000
        f3dc479f93bd1d77 0 324000
        30fc90bc6a32f2bb 0 336000
        563fa5e8841e26a0 0 348000
        f0846cb2a92de205 0 360000
        5e68d3cc634a13f8 0 372000
        fbc49881d596874a 0 384000
        f69deee4fe368ac1 0 396000
        ec2662965a72d48e 0 408000
        895b20ab8685866b 0 420000
        94010e36cbefcba2 0 432000
        c5171a0d7ffffe96 0 444000
        ebf2ded6ab59f840 0 456000
        23315d6993bf2bf8 0 468000
        50ad0cf365c80236 0 480000
        993e20ae67c1e00f 0 492000
        ea5209d17d8f1074 0 504000
        fca74be2124674ec 0 516000
        2e7d9040723a8059 1 0
        ce50b18e4ac50c6f 1 12000
        590efd6d56cb3e60 1 24000
        5b4a79763acb5dcd 1 36000
        48430e7e571daa7a 1 48000
        5e75414899257242 1 60000
        f64f49b2aa7812e1 1 72000
        d20c0d8c4533e95f 1 84000
        a9dccbf9ddd6fb9d 1 96000
        b50bbcaa9d6ac7a9 1 108000
        bfceb975ff4ed913 1 120000
        5d76cd828dbbec12 1 132000
        8b7db16f60e5ce78 1 144000
        2d61ea8b3f6cc850 1 156000
        aeb154fb4aeb5ade 1 168000
        3a1f976a61ac0a41 1 180000
        1a8450e47e2e7ea 1 192000
        b1e35e5992f33556 1 204000
        b79b5b429174ce56 1 216000
        bb762d038e0c832b 1 228000
        b2ed8f5b4a877258 1 240000
        a5f6339f0ba6958d 1 252000
        143d5c3d5ed6143c 1 264000
        65758c396bee3c9a 1 276000
        87298539e88380ee 1 288000
        ad04a033a2b4aad0 1 300000
        365d3b21cf86378 1 312000
        4490ebfe06294470 1 324000
        297fe11b1ca7aa6f 1 336000
        2d973b818e0b4b19 1 348000
        fd972be76a29d4c2 1 360000
        41e7a70de1d8d62e 1 372000
        13a64443eb3bb65f 1 384000
        6624e11baa1678d3 1 396000
        3c2254c5ae3ce02e 1 408000
        9ba33336dd9a616e 1 420000
        9ace08a76cb8f98e 1 432000
        95031785e006cc04 1 444000
        243065dbc1aaf2b4 1 456000
        f03df7c57dbe2218 1 468000
        23d86226ecf8698a 1 480000
        43175204b9aed8bd 1 492000
        6d6adb92187de562 1 504000
        369ff974cd2d1b85 1 516000
        caa464acc2ddae64 2 0
        e641c7b406e1675f 2 12000
        e4010035d7abfddb 2 24000
        a1caab62f27c11c1 2 36000
        3ea9d9016839b955 2 48000
        ce7c1e198a07dbc4 2 60000
        cbab083cc0efe3b4 2 72000
        b91433e7e4d88dc 2 84000
        768186512c814def 2 96000
        ca7dc1ce452128c 2 108000
        a4def5b8a4d21180 2 120000
        b18342a20a4d74d3 2 132000
        7041e82b7cb4b2f1 2 144000
        35e0ed14c12878ef 2 156000
        5c275c28baabbc37 2 168000
        41ea6f67f1178d7c 2 180000
        8727ce7940436d2 2 192000
        3f00ac89b3f76e87 2 204000
        eb3cf11977fcf488 2 216000
        5efa40d0599c1db3 2 228000
        dbeaef92a6a21d81 2 240000
        8a39a304ce8ed56f 2 252000
        d06cef6866d01b9b 2 264000
        118c368f4ecb73 2 276000
        2256d0f46758b951 2 288000
        8593ac5e32192ca5 2 300000
        a16ad5ef7da338e9 2 312000
        40fae01939bd821 2 324000
        2101b38e6faca15 2 336000
        260fe0cf6edd0c35 2 348000
        193f151e94b50c52 2 360000
        b2d8a44abaeecefe 2 372000
        a0f4c36ae0764869 2 384000
        c6a28a094d7e8033 2 396000
        d8cbea0c6de1e3d8 2 408000
        4f4f1d34003eb4c4 2 420000
        be632d9863a6e1f0 2 432000
        d9b242c3e05e546a 2 444000
        abd7ff27ccccb7d8 2 456000
        9cfd919be6c98f62 2 468000
        826f2835fc41cd75 2 480000
        710395b6a921d059 2 492000
        57187e8a65af38b 2 504000
        d9825c8f272c1271 2 516000
        3c107f6f8949f34 3 0
        776b3f4b60d90b47 3 12000
        d6df84f7752a4443 3 24000
        b6d6e07672d955f5 3 36000
        30d20bf4f681b01f 3 48000
        e56e6a4c2d84bbe0 3 60000
        1bec21f1e79aae1b 3 72000
        442184d65c92d3a0 3 84000
        b39e62e5dfd166cb 3 96000
        cfbbd5de4fa0860c 3 108000
        7db66a841db4258e 3 120000
        49e539a792c9f308 3 132000
        b340836ebbc3e4f2 3 144000
        99fbfc416d527625 3 156000
        6f300ce282f1ef37 3 168000
        f9c66869772f1297 3 180000
        46acba92800d6bc1 3 192000
        e981bf84d8a7f8f 3 204000
        3d099269b4b7800b 3 216000
        94ec5ee6f6124499 3 228000
        1a26494f079bdea 3 240000
        9059258879aa809e 3 252000
        55a4f784fa1646d 3 264000
        4061caee3f065085 3 276000
        38e4c6379ebf6413 3 288000
        53ae2a7453f1f697 3 300000
        60a00b31c3e90144 3 312000
        19e5ccb93d1438d1 3 324000
        efe9627097a44a13 3 336000
        2148e8c6580fc154 3 348000
        55622d1d054d0e39 3 360000
        aaaec85fcba6b3c7 3 372000
        851dbd73e86d6a3e 3 384000
        cad8a9f564488e12 3 396000
        c6fcc3a7ed0a63c7 3 408000
        8524aa3dfac34674 3 420000
        d4ac39d31f8e9909 3 432000
        aab418708e9b052 3 444000
        93f7775156680f04 3 456000
        ab55650834f6b04f 3 468000
        7f93d80d1a65d6cc 3 480000
        4c4d252f3fa56e80 3 492000
        2d091cd3f4442be2 3 504000
        f84efcfbd0355307 3 516000
        1beb82fd4b2f57b8 4 0
        95771aa401b0ec5c 4 12000
        c67a0e0c52d42ae0 4 24000
        acccfbb5ab2f0468 4 36000
        e265f704500349b0 4 48000
        92c8b31fd4153f06 4 60000
        4b8e8293db45bab4 4 72000
        65b9c03d8d59979c 4 84000
        4e8468cb1152d9f5 4 96000
        7c4d56718d650160 4 108000
        a3fe1ee92fecc884 4 120000
        203489a9c3d1c747 4 132000
        53ad4af8a265465b 4 144000
        5804c7796d36f13e 4 156000
        a76f93f62c58c386 4 168000
        7d8fb319e8986d6d 4 180000
        24db5ee17b72bce0 4 192000
        24ea254af280c8d8 4 204000
        f064b834ad35f748 4 216000
        e32d17dde9fa5ec6 4 228000
        4a4ef659bab890b0 4 240000
        f8b122abd9285f30 4 252000
        255fa01cb3a1f0a 4 264000
        fe6415e6a2ab6fbd 4 276000
        842dcd7d9fb1382b 4 288000
        5ec2d74f68db2326 4 300000
        df0a621345c371d9 4 312000
        5972e2f3ca1dbf7b 4 324000
        fc4714adae471e27 4 336000
        8e6cca3a8d42d262 4 348000
        8737e4167c56e010 4 360000
        7530be5fa412bc14 4 372000
        a4e5a25ffaa0bdbc 4 384000
        3204393506790a26 4 396000
        577e331d96092cd8 4 408000
        b67edf70e4f5b480 4 420000
        61671ece7535c8e 4 432000
        5b4c4aa79cba069f 4 444000
        7095ea634eca4413 4 456000
        c25dd000dc4c63f3 4 468000
        f48cd3b43186402c 4 480000
        a2ff8dbb9485c73a 4 492000
        cc6c5f5f43fd34ab 4 504000
        933446f2673d1c53 4 516000
        aad325c255f4855a 5 12000
        23dab36ec03c7a2 5 24000
        69ff85e862db72ed 5 36000
        673d4a9455558dc2 5 48000
        b6b2e715c82e068e 5 60000
        a8f16086600a633e 5 72000
        48ce5d0e0a1984cc 5 84000
        bc13375f90aca52b 5 96000
        dcb9124ee9172334 5 108000
        e926ad6c7f4b6c55 5 120000
        52ba365652947894 5 132000
        eef5a3ad55ae927 5 144000
        e6d617ed522a40c1 5 156000
        8247479a94cc918a 5 168000
        90e690529f326bdb 5 180000
        535c73c52b71e1d1 5 192000
        111a5321173c72d 5 204000
        4cba9a2ba1c3c18b 5 216000
        c25a4e0ca9fc3e58 5 228000
        2b2012d710bdef11 5 240000
        4bffd54a1411b218 5 252000
        800b72ba3be03d73 5 264000
        b2fb7d0e057f2d88 5 276000
        423a401013726f0e 5 288000
        7e0d3dd45f34c0ce 5 300000
        4a78044f042bd517 5 312000
        308321ad3487a500 5 324000
        5942680339d03892 5 336000
        d80136aad00fd6cd 5 348000
        c49580400e70f3be 5 360000
        a0fb3a7030e50caf 5 372000
        b2194a21c2931a08 5 384000
        888806d3f96977d 5 396000
        a2c2444fcfbe8093 5 408000
        229230e4443dd7b1 5 420000
        1d4f5868e92ea853 5 432000
        3eb53449c7f371da 5 444000
        a0921a0f183eb1ec 5 456000
        301f7b73c9b654e7 5 468000
        6a3ecb9563647480 5 480000
        f1dbf0330a22c5e 5 492000
        54868176620578ae 5 504000
        76e8aa8e83e41f24 5 516000
        17357daa1b772e60 6 0
        92aa16f5a684f81f 6 12000
        de17bc8c0044ad38 6 24000
        2eba4c3d38b9e4d9 6 36000
        61a260f645a03456 6 48000
        38935349fe0f38b0 6 84000
        5e138a1822c75d47 6 144000
        f21db7b9eb0a85cf 6 156000
        4942c6c3996982fe 6 168000
        b214807d785ee000 6 180000
        fdb83c63ae54ed47 7 0
        ea1adf89756b3487 7 12000
        b7be0804ab28890e 7 24000
        e080aab5600dd388 7 36000
        cf93b769ee7f961f 7 48000
        5f01611ba491080a 7 60000
        b5dc556993975f1c 7 72000
        ffa82101d41e1d8b 7 84000
        a6092ed940165e28 7 96000
        cb9a785ce469b8a7 7 108000
        7e8fc14c03d10e7 7 120000
        3519d25150cd4e1b 7 132000
        8385372568702c4e 7 144000
        538c17fcfdce5e8e 7 156000
        ae0661370b87a5bc 7 168000
        2b83d9cdb67e3924 7 180000
        78fe7350392fa6c2 7 192000
        160adf19768c90f9 7 204000
        6a96d78904597097 7 216000
        3d4251ac32a87e5 7 228000
        1aebd6d6382067bd 7 240000
        403a41070a7666cc 7 252000
        1cf1577e27ec2bb0 8 0
        4b7c69f6fb18cd5f 8 12000
        3e51a132ed0198fa 8 24000
        f030db4644eb9398 8 36000
        4ed523d8de6751e0 8 48000
        f40c3fa14cf45013 8 60000
        93fc8cd7b659658e 8 72000
        7ba0a90848445982 8 84000
        af68895444cc2f9b 8 96000
        8d1177f22716c8bb 8 108000
        6c4bc992656425c3 8 120000
        dc9130da0d278ebb 8 132000
        a2feebe7b2f7362d 8 144000
        9770b691350c63df 8 156000
        f02767d53ac6b9fa 8 168000
        1c549bdd6f270b51 8 180000
        dd47fe54af74ae25 8 192000
        1cffac5191cce7ee 8 204000
        f68e592613fe83f0 8 216000
        e6e6a397d6e617bb 8 228000
        54cc27bdb8c79c25 8 240000
        86716a9b23fdc002 8 252000
        e508cc4c58c0da51 8 264000
        ff397cbbd1dea34d 8 276000
        6fa7fcdd33717cf3 8 288000
        e627b9baccb043c9 8 300000
        256e32934ceefd28 8 312000
        c73ea98eb08dd031 8 324000
        6d84159d25c991ef 8 336000
        e816d953402b544b 9 12000
        3a7b29c0e54aeb01 9 24000
        9bc01c4469f96f22 9 36000
        7bf01e02905a9868 9 48000
        7097a34b95a6f10c 9 60000
        d4532436f400d622 9 72000
        7cc244b9901cc52a 9 84000
        cc862a72bba06784 9 96000
        362237be50b1a722 9 108000
        ea47717771b11929 9 120000
        7f29f2092223bf2c 9 132000
        c9316a53e424cd6c 9 144000
        151468004fd8dc9c 9 156000
        cd114375b3a90dd7 9 168000
        2af5a24da87420a9 10 0
        1f86e034b3e7638b 10 12000
        d453252f45b312fe 10 24000
        521acac07baec2e4 10 36000
        26ccd6cd4bbf266a 10 48000
        5787b8c1ef7cb501 10 60000
        a5c29946471715a7 10 72000
        4273dbc2de437ee5 10 84000
        e3464920ad2e2b0a 10 96000
        74d781771682f723 10 108000
        20116ec558fe39cf 10 120000
        be8fe1e3c735a4fa 10 132000
        ac1cde5a97ff482a 10 144000
        edc7ce88ea154699 10 156000
        f28413d24fd61095 10 168000
        bfc9863e3168208e 10 180000
        c1d4dd3d45a2d7d9 10 192000
        6d314f8044c298f6 10 204000
        8ce73b2cb8da346b 10 216000
        40494916ed56d6c7 10 228000
        8b4939c69c90633 10 240000
        d27d3b8d0bf3320b 10 252000
        b3790786af67667a 10 264000
        3cdba1dc3436b339 10 276000
        d90e467a7edb5d2e 10 288000
        add1cfa0fec4281e 10 300000
        495ddac440360ace 10 312000
        c9a65f84ab4fda07 10 324000
        9790681c2367181d 10 336000
        40d5a210dc44228a 10 348000
        21507cfd656c3bd1 10 360000
        3ebb9ec72ac95b11 10 372000
        8132828dc0c8a798 10 384000
        337fa4bbd9ffc165 10 396000
        aadffd0cb74d387 10 408000
        1a304bf3e0587ae1 10 420000
        aeb02c86f7847470 10 432000
        a7662fed9a98872 10 444000
        a0352185238c539b 10 456000
        460032594f405069 10 468000
        f4ac91a283abe3af 10 480000
        914fbfad34726884 10 492000
        d5f61125ad1e2af9 10 504000
        56b1c7743fb508d5 10 516000
        901b3aaa105c15b1 11 0
        fa04865a664aec6e 11 12000
        463c5b83d5606713 11 24000
        5f87f0618a87ad17 11 36000
        129ad2cc1d6ae538 11 48000
        7089a79ea69d2f90 11 60000
        176c147a156e02e 11 72000
        5ddba0539a275afa 11 84000
        345ff2ea619f6929 11 96000
        ebe8d4b87cc28add 11 108000
        abe4aeaac650cf5f 11 120000
        517306b2e36e02a7 11 132000
        b728a5b5b0a98459 11 144000
        6bf141a6d908eeaf 11 156000
        39bca27d645c182c 11 168000
        b2229ad3a1cf39e4 11 180000
        de9bca3bfb35f88b 11 192000
        e32359f953f8c0b7 11 204000
        facd4c488cf4898f 11 216000
        4270f1a9b67e0284 11 228000
        2f2896090bdae139 11 240000
        36c908a1342fdcd3 11 252000
        7b39d9a3f2bd491e 11 264000
        7f1560143eac2701 11 276000
        c2613cfd16fe8eaf 11 288000
        2ac4f21477cf4ec9 11 300000
        d48f9b941a64d202 11 312000
        6f197abd0a68428 11 324000
        b63dcf265e08c1a2 12 0
        74462dab0d9743e7 12 12000
        5e3f6bc3c9db988d 12 24000
        9d2c94d5241cae63 12 36000
        98d6b57a6d42cbb6 12 48000
        8c059942dc25d4fd 12 60000
        8f9ffd90cab7ffd3 12 72000
        f27f79f0f37214c8 12 84000
        bfea1f151bdeeef2 12 96000
        1a31ff94474b8071 12 108000
        5724c3d52a6e4760 12 120000
        219aef693964dce8 12 132000
        58c7d695600dd053 13 0
        a1178c8f5188db65 13 12000
        2b19eca36a9634a9 13 24000
        5ab081b08c100316 13 36000
        d5c375e8b6a66ca5 13 48000
        6b31a007b6ac212d 13 60000
        25bbd53442ae213c 13 72000
        512b00ae31f53cbb 13 84000
        d2b2ca9806baf667 13 96000
        9b6caaa70ab80391 13 108000
        34cbf06de4a0d644 13 120000
        1efe41418d4bdcf 13 132000
        5aa29cfb43ed1dd 13 144000
        354f4019eacab430 13 156000
        665858334099bc9 14 0
        41ad7dc3bbad4978 14 12000
        67fc6a57949453c9 14 24000
        c947a862e9931ed5 14 36000
        9d0c4c1013031a55 14 48000
        62c814560630c2be 14 60000
        93c9b137bf5c0500 14 72000
        a5f637d3e6d4a3ed 14 84000
        d218529acfd60ed5 14 96000
        e7b78f3c85106dc7 14 108000
        4b64541616369a58 14 120000
        6b87eb83c550e817 15 0
        1bbe25aef7553754 15 12000
        9599efc3f4ecfc41 15 24000
        c6552ae1a3e4af2b 15 36000
        c5769a617beeff0d 15 48000
        53b6a14ba3d124ae 15 60000
        d9be34bf66d58bc6 15 72000
        6335a851c7349617 15 84000
        ea50ae49c77a8cf0 15 108000
        6afef5ed66bed19c 15 120000
        6cc3621221aea115 15 132000
        7ba859bde5766004 15 144000
        54f71af47f87bedd 15 156000
        6eb50f8880b68125 15 168000
        67d90f9ab83253cc 15 180000
        5e42f890e706e40f 15 192000
        b718d9f1fcc69d9d 16 0
        fc1a70cebdfcecd0 16 12000
        38900566ac771b9b 16 24000
        2b851c12e4cd5091 16 36000
        b4eadf44822d5e7e 16 48000
        ea121661d9435a20 16 60000
        ac20d6a0d4d4648a 16 72000
        7bdcd649e574df52 16 84000
        16ac829e4c85b57d 16 96000
        af94579b89ee836b 16 108000
        439bb0f8ce00ccec 16 120000
        6749db8cb10ac81b 16 132000
        8e3f0178b214604 16 144000
        31b0d497ae868c46 16 156000
        488c3331e31fa1a8 16 168000
        10bdcb3310ec159 16 180000
        56637fb8e6281d9d 16 192000
        bddaab5125bbcd07 16 204000
        a39d567b45bb1322 16 216000
        1db46059150d446 16 228000
        497915e2c68c110d 16 240000
        7020291cb0f30971 16 252000
        a38b89627442ec98 16 264000
        f02efceadbd39fe2 17 0
        b6a8016d3e208b38 17 12000
        7be86b99b4245e1c 17 24000
        f008599047492459 17 36000
        69d697851c9fbaf2 17 48000
        a5f1f171ab8d3b3e 17 60000
        b11833ce67a5def2 17 72000
        b732abbfa34c34ed 17 84000
        c0af3bad71f489f2 17 96000
        caa3b1ac5ea28fe6 17 108000
        5203c0b0965f142f 17 120000
        9dab95e6b0f6e696 17 132000
        adffc06795f18be0 17 144000
        f045fe56c6be4ab7 17 156000
        411d50496d53352f 18 0
        1c88c22071444779 18 12000
        26cc07ed9ad53ba1 18 24000
        bb96a57e872db8d 18 36000
        ec6b819746c3a0ba 18 48000
        17f13cb7659e9588 18 60000
        2ec87b74bd9e25c8 18 72000
        6f867480feb80399 18 84000
        31736a5346de963f 18 96000
        540cb99e3421acb2 18 108000
        5d36c65b89bfccc 18 120000
        845ccb086dd55e1a 18 132000
        41123af86fa46a5f 18 144000
        807f0a917e626867 18 156000
        157eeec84889f09b 19 0
        a2c03aa225811011 19 12000
        f18658576387a907 19 24000
        7b0325671daf23fc 19 36000
        a96216a919a32ce4 19 48000
        1a4577979c219b19 19 60000
        85aa1fc028871f92 19 72000
        e5b0f55a2adfb326 19 84000
        ed5972228b90b135 19 96000
        473e5a8927b03667 19 108000
        9c481d4c6270b838 19 120000
        ba07b041ad6bf54b 19 132000
        542401ae0ef428f9 19 144000
        13c11357ec28181f 19 156000
        207849fb92b08faf 19 168000
        1a2c53ab0d3be7c3 19 180000
        763c36a0c3c1901b 19 192000
        64fdcd2a509435ad 20 0
        5d885c8985706736 20 12000
        5665ac0e8a8fc97 20 24000
        9c8c9cccf201bfcd 20 36000
        cb47f8f2379ee4aa 20 48000
        3ac141131be9972d 20 84000
        87277ed03673705 20 132000
        9696b9c67163e98b 20 144000
        9a51a34dd6b4492 20 156000
        897e5e7d05dcb72f 20 168000
        a86a123f9f053f32 20 180000
        68edf9df8cbe4e8a 21 0
        8a7549ead42b01eb 21 12000
        69f5bdf1eb7dcfda 21 24000
        385c39b17ec37805 21 36000
        b3b67a3373185e4e 21 48000
        1b7752fb533c2bd3 21 60000
        e799e04c65015641 21 72000
        993b843486723f4 21 84000
        524866a928e4a0d1 21 96000
        5789948e7c348483 21 108000
        de4276f590ac305 21 120000
        5818b925ef525226 21 132000
        5b28d7e067447083 21 144000
        88b567b6e99a9231 21 156000
        4bc6efa89660a757 21 168000
        15d8a039fe5aa4fe 22 0
        b617ecf064b7769 22 12000
        d3276a12727859a0 22 24000
        7c3062b504766f8e 22 36000
        1f0debb5856bb70 22 48000
        4291675b25a5e02a 22 60000
        59acb7f8ab4cfd67 22 72000
        cef6a9fa8bba5393 22 84000
        377f60edb04cac06 22 96000
        940a05c62aa6e1c5 22 108000
        8d96a6cd2ff039e8 22 120000
        40c06e9d9b37d8f0 22 132000
        91a8d6349493fae9 22 144000
        4b650887d5a4ab23 22 156000
        """.split(separator:"\n"){
            let fields=line.split(separator:" ")
            if fields.count==3,let h=UInt64(fields[0],radix:16),let id=Int(fields[1]),let position=Int(fields[2]){
                table[h]=(id,position)
            }
        }
        return table
    }()
}
