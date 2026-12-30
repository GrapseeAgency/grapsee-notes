package com.grapsee.notes

import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.NoSuchFileException
import java.nio.file.Path
import java.nio.file.StandardOpenOption.READ
import java.nio.file.attribute.BasicFileAttributes
import org.json.JSONObject

/**
 * Private document reads distinguish a missing entry from corrupt or
 * interrupted data. In particular a dangling link, device, directory, empty
 * file, changed length, or a file beyond an existing store limit must not be
 * mistaken for a fresh user notebook.
 */
internal fun readLocalRegularFile(path:Path, maximumBytes:Int=Int.MAX_VALUE):ByteArray? {
    require(maximumBytes>0)
    val attrs=try{Files.readAttributes(path,BasicFileAttributes::class.java,NOFOLLOW_LINKS)}
        catch(_:NoSuchFileException){return null}
    if(!attrs.isRegularFile||attrs.size() !in 1L..maximumBytes.toLong())throw InvalidNotebook()
    val bytes=ByteArray(attrs.size().toInt())
    Files.newInputStream(path,READ,NOFOLLOW_LINKS).use{source->
        var offset=0
        while(offset<bytes.size){
            val n=source.read(bytes,offset,bytes.size-offset)
            if(n<=0)throw InvalidNotebook()
            offset+=n
        }
        if(source.read()!=-1)throw InvalidNotebook()
    }
    return bytes
}

/**
 * Android's framework JSONObject accepts nonstandard syntax (including
 * repeated object keys) and its tokener uses NUL as an end sentinel. A
 * schema validator alone cannot distinguish these from a valid document.
 * Validate the original UTF-8 document before JSONObject builds its model,
 * so no silent recovery, duplicate-key overwrite or trailing hidden bytes
 * can authorize replacing the original private file.
 */
internal fun strictLocalJsonObject(bytes:ByteArray):JSONObject {
    val text=StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
    LocalJsonSyntax(text).validate()
    return JSONObject(text)
}

/** REPORT instead of String.toByteArray's silent substitution for broken
 * UTF-16. Validate escaped surrogate pairs too before a file is replaced. */
internal fun strictLocalJsonBytes(root:JSONObject):ByteArray {
    val text=root.toString()
    LocalJsonSyntax(text).validate()
    val encoded=StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(text))
    return ByteArray(encoded.remaining()).also{encoded.get(it)}
}

private class LocalJsonSyntax(private val text:String) {
    private var position=0
    // Existing notebook, template, reminder and scan schemas are shallow.
    // Bound recursion before a corrupted file can overflow the app stack.
    private val maximumDepth=64

    fun validate(){
        skipWhitespace()
        objectValue(0)
        skipWhitespace()
        if(position!=text.length)bad()
    }

    private fun bad():Nothing=throw InvalidNotebook()
    private fun peek():Char?=text.getOrNull(position)
    private fun take(c:Char):Boolean=if(peek()==c){position++;true}else false
    private fun expect(c:Char){if(!take(c))bad()}
    private fun skipWhitespace(){while(peek()==' '||peek()=='\t'||peek()=='\r'||peek()=='\n')position++}
    private fun depth(value:Int){if(value>maximumDepth)bad()}

    private fun objectValue(level:Int){
        depth(level);expect('{');skipWhitespace()
        if(take('}'))return
        val keys=HashSet<String>()
        while(true){
            val key=stringValue(true)
            if(!keys.add(key))bad()
            skipWhitespace();expect(':');value(level+1);skipWhitespace()
            if(take('}'))return
            expect(',');skipWhitespace()
        }
    }

    private fun arrayValue(level:Int){
        depth(level);expect('[');skipWhitespace()
        if(take(']'))return
        while(true){
            value(level+1);skipWhitespace()
            if(take(']'))return
            expect(',');skipWhitespace()
        }
    }

    private fun value(level:Int){
        depth(level);skipWhitespace()
        when(peek()){
            '{'->objectValue(level)
            '['->arrayValue(level)
            '"'->stringValue(false)
            't'->literal("true")
            'f'->literal("false")
            'n'->literal("null")
            '-'->number()
            else->if(peek()?.let{it in '0'..'9'}==true)number()else bad()
        }
    }

    private fun literal(literal:String){
        if(!text.startsWith(literal,position))bad()
        position+=literal.length
    }

    private fun number(){
        take('-')
        if(!take('0')){
            if(peek()?.let{it in '1'..'9'}!=true)bad()
            digits()
        }
        if(take('.'))digits()
        if(take('e')||take('E')){
            if(!take('+'))take('-')
            digits()
        }
    }
    private fun digits(){
        val first=position
        while(peek()?.let{it in '0'..'9'}==true)position++
        if(first==position)bad()
    }

    /** Decode keys only; skip potentially large notebook body/base64 strings
     * without another full copy. Escaped and literal spellings of a key
     * compare as their exact decoded UTF-16 sequence. */
    private fun stringValue(capture:Boolean):String {
        expect('"')
        val result=if(capture)StringBuilder()else null
        var high=false
        while(true){
            val raw=peek()?:bad()
            position++
            if(raw=='"'){if(high)bad();return result?.toString().orEmpty()}
            val char=if(raw=='\\'){
                val e=peek()?:bad();position++
                when(e){
                    '"','\\','/'->e
                    'b'->'\b'
                    'f'->'\u000c'
                    'n'->'\n'
                    'r'->'\r'
                    't'->'\t'
                    'u'->unicodeEscape()
                    else->bad()
                }
            }else{
                if(raw<' ')bad()
                raw
            }
            if(high){
                if(!Character.isLowSurrogate(char))bad()
                high=false
            }else{
                if(Character.isLowSurrogate(char))bad()
                high=Character.isHighSurrogate(char)
            }
            result?.append(char)
        }
    }
    private fun unicodeEscape():Char {
        var code=0
        repeat(4){
            val c=peek()?:bad();position++
            val n=when(c){
                in '0'..'9'->c-'0'
                in 'a'..'f'->c-'a'+10
                in 'A'..'F'->c-'A'+10
                else->bad()
            }
            code=code*16+n
        }
        return code.toChar()
    }
}
